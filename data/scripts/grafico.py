#!/usr/bin/env python3
"""Grafica las escrituras confirmadas por segundo alrededor de la caida (se ejecuta en WSL).

Lee serie_<experimento>.csv y resumen_<experimento>.txt generados por analizar.py.
Requiere matplotlib: sudo apt install -y python3-matplotlib
Uso: python3 grafico.py --salida ../evidencias async-1 sync-1
"""
import argparse
import csv
import os
import re

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402


def leer_rto(ruta):
    with open(ruta) as f:
        m = re.search(r"RTO medido \.+ ([0-9.]+) s", f.read())
    return float(m.group(1)) if m else None


def main():
    p = argparse.ArgumentParser()
    p.add_argument("experimentos", nargs="+")
    p.add_argument("--salida", default=".")
    a = p.parse_args()

    fig, ejes = plt.subplots(len(a.experimentos), 1, figsize=(10, 3.2 * len(a.experimentos)), squeeze=False)
    for eje, exp in zip(ejes[:, 0], a.experimentos):
        xs, ys = [], []
        with open(os.path.join(a.salida, f"serie_{exp}.csv")) as f:
            for r in csv.DictReader(f):
                xs.append(int(r["segundo_desde_t0"]))
                ys.append(int(r["escrituras_confirmadas"]))
        rto = leer_rto(os.path.join(a.salida, f"resumen_{exp}.txt"))
        eje.plot(xs, ys, linewidth=1.4)
        eje.axvline(0, color="tab:red", linestyle="--", label="Caida del primario (T0)")
        if rto is not None:
            eje.axvline(rto, color="tab:green", linestyle="--", label=f"Nuevo primario acepta escrituras (RTO = {rto:.1f} s)")
        eje.set_title(f"Experimento {exp}")
        eje.set_xlabel("Segundos desde T0")
        eje.set_ylabel("Escrituras/s")
        eje.set_xlim(-60, max(120, (rto or 0) + 60))
        eje.grid(alpha=0.3)
        eje.legend(loc="lower right", fontsize=8)
    fig.tight_layout()
    destino = os.path.join(a.salida, "grafico_failover.png")
    fig.savefig(destino, dpi=150)
    print(f"Grafico guardado en {destino}")


if __name__ == "__main__":
    main()
