#!/usr/bin/env python3
"""Tarea 7: capacidad del cluster y presupuesto de conexiones a PostgreSQL (ADR-0014).

Uso:  kubectl get nodes -o json > /tmp/n.json; kubectl get pods -A -o json > /tmp/p.json
      scaling/capacidad.py /tmp/n.json /tmp/p.json        (lo hace scaling/capacidad.sh)

Calcula, por nodo: CPU y memoria asignables, suma de requests de los pods vivos y lo que queda libre;
cuantas replicas MAS de pedidos-api caben (request de la aplicacion + sidecar) y el presupuesto de
conexiones a PostgreSQL con los maximos configurados del HPA y de KEDA.
"""
import json
import sys


def cpu_m(v):
    v = str(v)
    return float(v[:-1]) if v.endswith("m") else float(v) * 1000


def mem_mi(v):
    v = str(v)
    for suf, f in (("Ki", 1 / 1024), ("Mi", 1), ("Gi", 1024), ("K", 1 / 1048.576), ("M", 1 / 1.048576), ("G", 953.674)):
        if v.endswith(suf):
            return float(v[: -len(suf)]) * f
    return float(v) / 1048576


def pedido_pod(pod):
    """Requests del pod: contenedores normales + sidecars nativos (initContainers con restartPolicy
    Always, que es como Istio inyecta el proxy en versiones recientes)."""
    c = m = 0.0
    sidecars = [x for x in pod["spec"].get("initContainers", []) if x.get("restartPolicy") == "Always"]
    for cont in pod["spec"].get("containers", []) + sidecars:
        req = cont.get("resources", {}).get("requests", {})
        c += cpu_m(req.get("cpu", "0"))
        m += mem_mi(req.get("memory", "0"))
    return c, m


nodos = json.load(open(sys.argv[1]))["items"]
pods = [p for p in json.load(open(sys.argv[2]))["items"] if p["status"].get("phase") in ("Running", "Pending")]
libre_total_c = libre_total_m = 0.0
print(f"{'nodo':8} {'CPU asign.':>10} {'CPU pedida':>10} {'CPU libre':>9} | {'RAM asign.':>10} {'RAM pedida':>10} {'RAM libre':>9}")
libres = []
for n in nodos:
    nombre = n["metadata"]["name"]
    ac, am = cpu_m(n["status"]["allocatable"]["cpu"]), mem_mi(n["status"]["allocatable"]["memory"])
    uc = um = 0.0
    for p in pods:
        if p["spec"].get("nodeName") == nombre:
            c, m = pedido_pod(p)
            uc, um = uc + c, um + m
    libres.append((ac - uc, am - um))
    libre_total_c += ac - uc
    libre_total_m += am - um
    print(f"{nombre:8} {ac:9.0f}m {uc:9.0f}m {ac - uc:8.0f}m | {am:8.0f}Mi {um:8.0f}Mi {am - um:7.0f}Mi")

pend = [p["metadata"]["namespace"] + "/" + p["metadata"]["name"] for p in pods if p["status"]["phase"] == "Pending"]
print(f"Pods en Pending: {len(pend)} {' '.join(pend)}")

api = [p for p in pods if p["metadata"]["namespace"] == "logiandes" and p["metadata"].get("labels", {}).get("app") == "pedidos-api"]
if api:
    c, m = pedido_pod(api[0])
    caben = sum(int(min(lc // c if c else 0, lm // m if m else 0)) for lc, lm in libres)
    print(f"Cada replica de pedidos-api pide {c:.0f}m de CPU y {m:.0f}Mi (aplicacion + sidecar).")
    print(f"Replicas actuales: {len(api)}. Caben {caben} replicas mas en el espacio libre -> maximo por CPU/RAM = {len(api) + caben}.")
print("Recuerde: los consumidores de KEDA compiten por el mismo espacio libre cuando escalan.")

# Presupuesto de conexiones a PostgreSQL con los maximos configurados (ADR-0014).
presupuesto = [
    ("pedidos-api (HPA max 6) x (API_POOL 6 + 1 ping)", 6 * 7),
    ("relevos (3 despliegues x 4 hilos)", 12),
    ("orquestador, credito, despacho (1 c/u)", 3),
    ("facturacion (KEDA max 6) + rastreo (max 4) + notificaciones (max 4)", 14),
    ("facturacion-consulta (2 replicas, conexion por consulta, estimado)", 4),
    ("Keycloak (pool propio, estimado)", 15),
]
total = sum(x for _, x in presupuesto)
print("\nPresupuesto de conexiones a PostgreSQL en el peor caso (todos los maximos a la vez):")
for nombre, x in presupuesto:
    print(f"  {x:3}  {nombre}")
print(f"  ---\n  {total:3}  de max_connections = 100 (3 reservadas para superusuario) -> margen {97 - total}")
