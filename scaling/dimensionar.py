#!/usr/bin/env python3
"""Dimensiona requests y limits con datos (Tarea 7, Paso 1) y genera k8s/base/recursos/<despliegue>.yaml.

Uso (con el tunel abierto y "kubectl -n monitoreo port-forward svc/prometheus-operated 9090" en otra terminal):
  scaling/dimensionar.py --provisional                 # valores iniciales (antes de medir)
  scaling/dimensionar.py --desde 2026-12-16T15:00:00Z --hasta 2026-12-16T15:10:00Z
                                                        # ventana de la carga moderada (load/moderada.js)

Que mide, por contenedor (aplicacion "servicio" y sidecar "istio-proxy") y por despliegue:
  - CPU: percentil 95 del consumo (rate de container_cpu_usage_seconds_total cada 15 s) en la ventana;
  - memoria: percentil 95 del working set (la memoria que el kernel no puede recuperar).
Se toma el MAXIMO entre las replicas del despliegue.

Reglas (ADR-0014):
  request de CPU      = p95 de CPU redondeado hacia arriba a 5m (minimo 10m)
  request de memoria  = p95 de memoria x 1,15, redondeado a 8 MiB (minimo 48 MiB app / 32 MiB sidecar)
  limit de memoria    = 2 x request (minimo 128 MiB): margen para picos sin que el nodo se quede sin RAM
  limit de CPU        = 1 nucleo en la aplicacion (Python usa en la practica un solo nucleo por el GIL);
                        500m en los sidecars (1 nucleo en el de pedidos-api, que recibe todo el trafico)
  pedidos-api         = el request de CPU se calcula con el costo por solicitud c (segundos de CPU por
                        solicitud) para que una replica al objetivo del HPA (RPS_OBJETIVO solicitudes/s)
                        use el 60 % de su request:  request = c x RPS_OBJETIVO / 0,60
                        Asi las dos metricas del HPA (CPU 60 % y solicitudes/s) apuntan al mismo punto.
"""
import argparse
import csv
import datetime as dt
import json
import math
import os
import re
import sys
import urllib.parse
import urllib.request

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DESTINO = os.path.join(RAIZ, "k8s", "base", "recursos")
EVID = os.path.join(RAIZ, "scaling", "evidencias")
RPS_OBJETIVO = 30          # debe coincidir con averageValue del HPA (scaling/hpa-pedidos-api.yaml)
UTIL_OBJETIVO = 0.60       # averageUtilization del HPA

DESPLIEGUES = ["pedidos-api", "pedidos-relevo", "orquestador", "credito", "credito-relevo", "despacho",
               "despacho-relevo", "rastreo", "facturacion", "facturacion-consulta", "notificaciones"]

# Valores iniciales (antes de medir): consumo esperado con carga baja. Se reemplazan en el Paso 1.
#                       app: cpu_m, mem_Mi        sidecar: cpu_m, mem_Mi
PROVISIONAL = {d: ((30, 80), (20, 48)) for d in DESPLIEGUES}
PROVISIONAL["pedidos-api"] = ((150, 96), (50, 64))
PROVISIONAL["orquestador"] = ((50, 80), (20, 48))
PROVISIONAL["rastreo"] = ((50, 80), (20, 48))
PROVISIONAL["facturacion"] = ((50, 80), (20, 48))
PROVISIONAL["facturacion-consulta"] = ((20, 64), (20, 48))


def redondear(valor, paso):
    return int(math.ceil(valor / paso) * paso)


def reglas(despliegue, cpu_app_m, mem_app_mi, cpu_side_m, mem_side_mi):
    app_req_cpu = max(10, redondear(cpu_app_m, 5))
    app_req_mem = max(48, redondear(mem_app_mi * 1.15, 8))
    side_req_cpu = max(10, redondear(cpu_side_m, 5))
    side_req_mem = max(32, redondear(mem_side_mi * 1.15, 8))
    return {
        "app": {"req_cpu": app_req_cpu, "req_mem": app_req_mem, "lim_cpu": 1000, "lim_mem": max(128, 2 * app_req_mem)},
        "sidecar": {"req_cpu": side_req_cpu, "req_mem": side_req_mem,
                    "lim_cpu": 1000 if despliegue == "pedidos-api" else 500, "lim_mem": max(128, 2 * side_req_mem)},
    }


def cpu(m):
    return f"{m}m"


def escribir(despliegue, r, origen):
    a, s = r["app"], r["sidecar"]
    texto = f"""# Requests y limits de {despliegue} (Tarea 7, Paso 1). Generado por scaling/dimensionar.py: no editar a mano.
# Origen: {origen}
# Contenedor "servicio" = aplicacion; las anotaciones fijan los recursos del sidecar istio-proxy.
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {despliegue}
  namespace: logiandes
spec:
  template:
    metadata:
      annotations:
        sidecar.istio.io/proxyCPU: "{cpu(s['req_cpu'])}"
        sidecar.istio.io/proxyCPULimit: "{cpu(s['lim_cpu'])}"
        sidecar.istio.io/proxyMemory: "{s['req_mem']}Mi"
        sidecar.istio.io/proxyMemoryLimit: "{s['lim_mem']}Mi"
    spec:
      containers:
        - name: servicio
          resources:
            requests:
              cpu: {cpu(a['req_cpu'])}
              memory: {a['req_mem']}Mi
            limits:
              cpu: {cpu(a['lim_cpu'])}
              memory: {a['lim_mem']}Mi
"""
    with open(os.path.join(DESTINO, f"{despliegue}.yaml"), "w") as f:
        f.write(texto)


def consultar(url, expr, momento):
    q = urllib.parse.urlencode({"query": expr, "time": momento})
    with urllib.request.urlopen(f"{url}/api/v1/query?{q}", timeout=30) as r:
        datos = json.load(r)
    if datos.get("status") != "success":
        raise SystemExit(f"Prometheus respondio con error: {datos}")
    return datos["data"]["result"]


def despliegue_de(pod):
    m = re.match(r"^(.*)-[a-z0-9]{8,10}-[a-z0-9]{5}$", pod)
    return m.group(1) if m else pod


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--provisional", action="store_true", help="escribe los valores iniciales sin medir")
    p.add_argument("--prometheus", default="http://127.0.0.1:9090")
    p.add_argument("--desde", help="inicio de la ventana de carga moderada (UTC, ISO 8601)")
    p.add_argument("--hasta", help="fin de la ventana (UTC, ISO 8601)")
    a = p.parse_args()
    os.makedirs(DESTINO, exist_ok=True)
    os.makedirs(EVID, exist_ok=True)

    if a.provisional:
        for d, ((ac, am), (sc, sm)) in PROVISIONAL.items():
            escribir(d, reglas(d, ac, am / 1.15, sc, sm / 1.15), "valores provisionales (antes de medir)")
        print(f"Valores provisionales escritos en {DESTINO}")
        return

    if not (a.desde and a.hasta):
        sys.exit("Indique --desde y --hasta (la ventana de la carga moderada) o use --provisional.")
    t0 = dt.datetime.fromisoformat(a.desde.replace("Z", "+00:00"))
    t1 = dt.datetime.fromisoformat(a.hasta.replace("Z", "+00:00"))
    ventana = int((t1 - t0).total_seconds())
    if ventana < 300:
        sys.exit("La ventana debe durar al menos 5 minutos.")
    momento = t1.timestamp()
    sel = 'namespace="logiandes",container=~"servicio|istio-proxy"'
    q_cpu = f'quantile_over_time(0.95, rate(container_cpu_usage_seconds_total{{{sel}}}[1m])[{ventana}s:15s])'
    q_mem = f'quantile_over_time(0.95, container_memory_working_set_bytes{{{sel}}}[{ventana}s:15s])'
    medidas = {}  # (despliegue, contenedor) -> [cpu_m, mem_mi]
    for expr, i, factor in ((q_cpu, 0, 1000.0), (q_mem, 1, 1 / 1048576)):
        for serie in consultar(a.prometheus, expr, momento):
            pod, cont = serie["metric"].get("pod", ""), serie["metric"].get("container", "")
            d = despliegue_de(pod)
            if d not in DESPLIEGUES:
                continue
            valor = float(serie["value"][1]) * factor
            par = medidas.setdefault((d, cont), [0.0, 0.0])
            par[i] = max(par[i], valor)

    # Costo de CPU por solicitud de pedidos-api (contenedor de la aplicacion).
    rps = consultar(a.prometheus, f'sum(rate(istio_requests_total{{reporter="destination",'
                    f'destination_workload="pedidos-api",destination_workload_namespace="logiandes"}}[{ventana}s]))', momento)
    cpu_api = consultar(a.prometheus, f'sum(rate(container_cpu_usage_seconds_total{{namespace="logiandes",'
                        f'pod=~"pedidos-api-.*",container="servicio"}}[{ventana}s]))', momento)
    rps = float(rps[0]["value"][1]) if rps else 0.0
    cpu_api = float(cpu_api[0]["value"][1]) if cpu_api else 0.0
    costo = cpu_api / rps if rps > 0 else 0.0

    filas = []
    for d in DESPLIEGUES:
        ac, am = medidas.get((d, "servicio"), [0.0, 0.0])
        sc, sm = medidas.get((d, "istio-proxy"), [0.0, 0.0])
        if am == 0:
            print(f"AVISO: sin datos de {d} en la ventana (¿estaba en cero replicas?). Se conserva su archivo actual.")
            continue
        base_cpu = ac
        if d == "pedidos-api" and costo > 0:
            base_cpu = max(ac, costo * RPS_OBJETIVO / UTIL_OBJETIVO * 1000)
        r = reglas(d, base_cpu, am, sc, sm)
        escribir(d, r, f"medicion {a.desde} a {a.hasta} (carga moderada)")
        filas.append([d, round(ac, 1), round(am, 1), round(sc, 1), round(sm, 1),
                      r["app"]["req_cpu"], r["app"]["req_mem"], r["app"]["lim_cpu"], r["app"]["lim_mem"],
                      r["sidecar"]["req_cpu"], r["sidecar"]["req_mem"], r["sidecar"]["lim_cpu"], r["sidecar"]["lim_mem"]])

    cab = ["despliegue", "p95_cpu_app_m", "p95_mem_app_Mi", "p95_cpu_sidecar_m", "p95_mem_sidecar_Mi",
           "req_cpu_app_m", "req_mem_app_Mi", "lim_cpu_app_m", "lim_mem_app_Mi",
           "req_cpu_sidecar_m", "req_mem_sidecar_Mi", "lim_cpu_sidecar_m", "lim_mem_sidecar_Mi"]
    with open(os.path.join(EVID, "dimensionamiento.csv"), "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(cab)
        w.writerows(filas)
    print(f"Ventana: {a.desde} -> {a.hasta} ({ventana} s)")
    print(f"pedidos-api: {rps:.1f} solicitudes/s, {cpu_api * 1000:.0f}m de CPU -> costo {costo * 1000:.2f} ms de CPU por "
          f"solicitud; request = costo x {RPS_OBJETIVO} / {UTIL_OBJETIVO} = {costo * RPS_OBJETIVO / UTIL_OBJETIVO * 1000:.0f}m")
    print(f"{'despliegue':22} {'p95 CPU':>8} {'p95 mem':>8} | {'req CPU':>8} {'req mem':>8} {'lim CPU':>8} {'lim mem':>8} | sidecar req")
    for x in filas:
        print(f"{x[0]:22} {x[1]:7.1f}m {x[2]:6.1f}Mi | {x[5]:7}m {x[6]:6}Mi {x[7]:7}m {x[8]:6}Mi | {x[9]}m {x[10]}Mi")
    with open(os.path.join(EVID, "costo-por-solicitud.txt"), "w") as f:
        f.write(f"ventana={a.desde}..{a.hasta} rps={rps:.2f} cpu_app_pedidos_api_m={cpu_api * 1000:.1f} "
                f"costo_ms_cpu_por_solicitud={costo * 1000:.3f}\n")
    print(f"Archivos escritos en {DESTINO} y {EVID}/dimensionamiento.csv")


if __name__ == "__main__":
    main()
