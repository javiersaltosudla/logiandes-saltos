#!/usr/bin/env python3
"""Calcula RTO, RPO y latencias de un experimento de conmutacion (Tarea 3).

- RTO medido: tiempo entre la caida (T0) y la primera escritura iniciada y confirmada despues de T0,
  que necesariamente la acepto el nuevo primario.
- RPO medido: identificadores confirmados al cliente (ACK) que NO existen en el nuevo primario.
  Tambien se expresa en segundos: T0 menos la hora del ACK perdido mas antiguo.
- Latencia de escritura: p50, p95 y p99 de los ACK anteriores a T0 (operacion normal).

Se ejecuta en el nodo de aplicacion, con las mismas variables PG* del generador.
Uso: python3 analizar.py --experimento async-1 --modo asincrono --t0 1764950671.123456 [--salida resultados]
"""
import argparse
import csv
import math
import os
from datetime import datetime, timezone

import psycopg


def iso(t):
    return datetime.fromtimestamp(t, timezone.utc).isoformat(timespec="milliseconds")


def percentil(valores, p):
    # Metodo del rango mas cercano (nearest-rank).
    if not valores:
        return float("nan")
    v = sorted(valores)
    k = max(1, math.ceil(p / 100.0 * len(v)))
    return v[k - 1]


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--experimento", required=True)
    p.add_argument("--modo", required=True, choices=["asincrono", "sincrono"])
    p.add_argument("--t0", required=True, type=float, help="Hora de la caida (epoch, la imprime caida-primario.sh)")
    p.add_argument("--salida", default="resultados")
    a = p.parse_args()

    acks = []
    with open(os.path.join(a.salida, f"acks_{a.experimento}.csv")) as f:
        for r in csv.DictReader(f):
            acks.append((float(r["epoch"]), int(r["id"]), float(r["latencia_ms"])))
    errores = []
    ruta_err = os.path.join(a.salida, f"errores_{a.experimento}.csv")
    if os.path.exists(ruta_err):
        with open(ruta_err) as f:
            errores = [float(r["epoch"]) for r in csv.DictReader(f)]

    antes = [x for x in acks if x[0] < a.t0]
    despues = [x for x in acks if x[0] - x[2] / 1000.0 >= a.t0]
    if not despues:
        raise SystemExit("No hay escrituras confirmadas despues de T0: el nuevo primario aun no acepta escrituras.")

    t_primera = despues[0][0]
    t_ultima_antes = antes[-1][0] if antes else float("nan")
    rto = t_primera - a.t0

    # RPO: ACK recibidos por el cliente que no estan en el nuevo primario.
    with psycopg.connect(connect_timeout=5) as conn:
        filas = conn.execute(
            "SELECT id FROM prueba_failover WHERE experimento = %s", (a.experimento,)
        ).fetchall()
        primario = conn.execute("SELECT inet_server_addr()::text").fetchone()[0]
    existentes = {r[0] for r in filas}
    perdidos = sorted([x for x in acks if x[1] not in existentes], key=lambda x: x[1])
    rpo_ids = len(perdidos)
    rpo_s = (a.t0 - perdidos[0][0]) if perdidos else 0.0

    lat = [x[2] for x in antes]
    p50, p95, p99 = percentil(lat, 50), percentil(lat, 95), percentil(lat, 99)
    errores_ventana = [e for e in errores if e >= a.t0 and e <= t_primera]

    lineas = [
        f"Experimento ............................... {a.experimento} ({a.modo})",
        f"T0, caida del primario .................... {iso(a.t0)}",
        f"Ultimo ACK antes de T0 .................... {iso(t_ultima_antes)}",
        f"Primer ACK del nuevo primario ............. {iso(t_primera)}",
        f"RTO medido ................................ {rto:.2f} s",
        f"ACK totales / identificadores perdidos .... {len(acks)} / {rpo_ids}",
        f"RPO medido ................................ {rpo_ids} escrituras confirmadas perdidas ({rpo_s:.2f} s)",
        f"Identificadores perdidos .................. {[x[1] for x in perdidos][:50]}",
        f"Errores del cliente durante la ventana .... {len(errores_ventana)}",
        f"Latencia de escritura antes de T0 (n={len(lat)}) . p50={p50:.2f} ms  p95={p95:.2f} ms  p99={p99:.2f} ms",
        f"Nuevo primario (IP del nodo) ............... {primario} (nodo que respondio)",
    ]
    texto = "\n".join(lineas)
    print(texto)
    with open(os.path.join(a.salida, f"resumen_{a.experimento}.txt"), "w") as f:
        f.write(texto + "\n")

    # Serie de escrituras confirmadas por segundo, relativa a T0 (para el grafico).
    inicio = int(math.floor(acks[0][0] - a.t0))
    fin = int(math.ceil(acks[-1][0] - a.t0))
    cuenta = {s: 0 for s in range(inicio, fin + 1)}
    for x in acks:
        cuenta[int(math.floor(x[0] - a.t0))] += 1
    with open(os.path.join(a.salida, f"serie_{a.experimento}.csv"), "w") as f:
        f.write("segundo_desde_t0,escrituras_confirmadas\n")
        for s in sorted(cuenta):
            f.write(f"{s},{cuenta[s]}\n")

    ruta_tabla = os.path.join(a.salida, "resultados.csv")
    nueva = not os.path.exists(ruta_tabla)
    with open(ruta_tabla, "a") as f:
        if nueva:
            f.write("experimento,modo,rto_s,rpo_ids,rpo_s,p50_ms,p95_ms,p99_ms,acks_totales\n")
        f.write(f"{a.experimento},{a.modo},{rto:.2f},{rpo_ids},{rpo_s:.2f},{p50:.2f},{p95:.2f},{p99:.2f},{len(acks)}\n")


if __name__ == "__main__":
    main()
