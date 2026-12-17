#!/usr/bin/env python3
"""Registra cada 15 s (o menos) el estado del escalado durante una prueba (Tarea 7, Paso 4).

Uso:  load/registrar.py --salida load/resultados/<id>.csv [--cada 15] [--prometheus http://127.0.0.1:9090]
Se detiene con Ctrl+C o SIGTERM (load/ejecutar.sh lo hace al terminar la prueba).

Columnas: hora UTC, segundos desde el inicio, solicitudes/s y p95 de pedidos-api, tasa de error 5xx,
replicas deseadas (HPA) y listas por servicio, pods en Pending, longitud de cada cola de negocio,
CPU de pedidos-api (% del request, maximo y promedio entre pods) y CPU maxima de los nodos.
"""
import argparse
import csv
import datetime as dt
import json
import signal
import sys
import time
import urllib.parse
import urllib.request

API = 'reporter="destination",destination_workload="pedidos-api",destination_workload_namespace="logiandes"'
CPU_API = ('100 * sum by (pod) (rate(container_cpu_usage_seconds_total{namespace="logiandes",container="servicio",'
           'pod=~"pedidos-api-.*"}[1m])) / sum by (pod) (kube_pod_container_resource_requests{namespace="logiandes",'
           'container="servicio",resource="cpu",pod=~"pedidos-api-.*"})')
CONSULTAS = [
    ("rps_api", f'sum(rate(istio_requests_total{{{API}}}[1m]))'),
    ("p95_api_ms", f'histogram_quantile(0.95, sum by (le) (rate(istio_request_duration_milliseconds_bucket{{{API}}}[1m])))'),
    ("error_5xx_pct", f'100 * sum(rate(istio_requests_total{{{API},response_code=~"5.."}}[1m])) / '
                      f'clamp_min(sum(rate(istio_requests_total{{{API}}}[1m])), 1e-9)'),
    ("hpa_api_deseadas", 'max(kube_horizontalpodautoscaler_status_desired_replicas{namespace="logiandes",horizontalpodautoscaler="pedidos-api"})'),
]
for d in ("pedidos-api", "facturacion", "rastreo", "notificaciones", "orquestador"):
    CONSULTAS.append((f"listas_{d}", f'sum(kube_deployment_status_replicas_ready{{namespace="logiandes",deployment="{d}"}})'))
for d in ("facturacion", "rastreo", "notificaciones"):
    CONSULTAS.append((f"deseadas_{d}", f'max(kube_deployment_spec_replicas{{namespace="logiandes",deployment="{d}"}})'))
CONSULTAS.append(("pending", 'sum(kube_pod_status_phase{phase="Pending"})'))
for q in ("saga-pedidos", "credito", "despacho", "rastreo", "facturacion", "notificaciones"):
    CONSULTAS.append((f"cola_{q}", f'sum(rabbitmq_detailed_queue_messages{{vhost="logiandes",queue="q.{q}"}})'))
CONSULTAS += [
    ("cpu_api_max_pct", f"max({CPU_API})"),
    ("cpu_api_prom_pct", f"avg({CPU_API})"),
    ("cpu_nodo_max_pct", '100 * max(1 - avg by (instance) (rate(node_cpu_seconds_total{mode="idle"}[1m])))'),
]

seguir = True


def parar(*_):
    global seguir
    seguir = False


def valor(url, expr):
    q = urllib.parse.urlencode({"query": expr})
    try:
        with urllib.request.urlopen(f"{url}/api/v1/query?{q}", timeout=10) as r:
            res = json.load(r)["data"]["result"]
        if not res:
            return ""
        v = float(res[0]["value"][1])
        return "" if v != v else round(v, 2)  # NaN -> vacio
    except Exception:  # noqa: BLE001 - un fallo puntual no detiene el registro
        return ""


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--salida", required=True)
    p.add_argument("--cada", type=float, default=15.0)
    p.add_argument("--prometheus", default="http://127.0.0.1:9090")
    a = p.parse_args()
    if a.cada > 15:
        sys.exit("El enunciado pide registrar cada 15 s o menos.")
    signal.signal(signal.SIGTERM, parar)
    signal.signal(signal.SIGINT, parar)
    t0 = time.time()
    with open(a.salida, "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["hora_utc", "t_s"] + [c for c, _ in CONSULTAS])
        while seguir:
            inicio = time.time()
            fila = [dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), round(inicio - t0)]
            fila += [valor(a.prometheus, e) for _, e in CONSULTAS]
            w.writerow(fila)
            f.flush()
            while seguir and time.time() - inicio < a.cada:
                time.sleep(0.5)


if __name__ == "__main__":
    main()
