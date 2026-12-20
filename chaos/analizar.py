#!/usr/bin/env python3
"""Proyecto Final, Componente 4: resume la sonda de un experimento.

Lee el CSV de chaos/sonda.py y la marca de tiempo T0 de la falla inyectada, y calcula:
  - intentos, exitos (201) y fallas, antes / durante / despues de la falla;
  - interrupcion vista por el cliente (RTO observado): desde la primera falla posterior a T0 hasta el
    primer 201 desde el cual hay al menos 30 s seguidos sin fallas;
  - si no hubo ninguna falla: interrupcion 0 s (la falla quedo absorbida por la redundancia);
  - latencia p50/p95/max de los 201 antes y despues de T0;
  - si hay filas FACTURA (experimento de latencia): codigos y p50/p95/max de esa ruta antes y despues;
  - archivo <csv>.confirmados con los pedido_id que recibieron 201 (para verificar-pedidos.sh).
Uso: analizar.py sonda.csv --t0 <epoch> [--rto-objetivo 900]
"""
import argparse, csv


def pct(v, p):
    if not v:
        return 0.0
    v = sorted(v)
    return v[min(len(v) - 1, int(round(p / 100 * (len(v) - 1))))]


def main():
    a = argparse.ArgumentParser()
    a.add_argument("csv")
    a.add_argument("--t0", type=float, required=True)
    a.add_argument("--rto-objetivo", type=float, default=900)
    a.add_argument("--estable-s", type=float, default=30)
    o = a.parse_args()
    todas = list(csv.DictReader(open(o.csv)))
    filas = sorted(([float(r["t_epoch"]), int(r["codigo"]), float(r["ms"]), r["pedido_id"]]
                    for r in todas if r["ruta"] == "POST"), key=lambda x: x[0])
    fact = [[float(r["t_epoch"]), int(r["codigo"]), float(r["ms"])] for r in todas if r["ruta"] == "FACTURA"]
    ok = lambda f: f[1] == 201
    antes = [f for f in filas if f[0] < o.t0]
    despues = [f for f in filas if f[0] >= o.t0]
    fallas = [f for f in despues if not ok(f)]
    if fallas:
        inicio = fallas[0][0]
        recuperado = None
        for i, f in enumerate(despues):
            if f[0] <= inicio or not ok(f):
                continue
            ventana = [g for g in despues[i:] if g[0] <= f[0] + o.estable_s]
            if all(ok(g) for g in ventana) and despues[-1][0] >= f[0] + o.estable_s:
                recuperado = f[0]
                break
        rto = (recuperado - inicio) if recuperado else float("nan")
    else:
        inicio = recuperado = None
        rto = 0.0
    codigos = {}
    for f in fallas:
        codigos[f[1]] = codigos.get(f[1], 0) + 1
    lat_a = [f[2] for f in antes if ok(f)]
    lat_d = [f[2] for f in despues if ok(f)]
    with open(o.csv + ".confirmados", "w") as g:
        g.write("\n".join(f[3] for f in filas if ok(f) and f[3]) + "\n")
    print(f"archivo                      {o.csv}")
    print(f"intentos                     {len(filas)}  (antes de T0: {len(antes)}, desde T0: {len(despues)})")
    print(f"exitos_201                   {sum(ok(f) for f in filas)}")
    print(f"fallas_desde_t0              {len(fallas)}  por codigo: {codigos or '-'}  (0 = sin respuesta, -1 = sin token)")
    print(f"primera_falla_s_desde_t0     {'-' if inicio is None else round(inicio - o.t0, 1)}")
    print(f"interrupcion_cliente_s       {'sin recuperacion estable' if rto != rto else round(rto, 1)}")
    print(f"rto_objetivo_s               {o.rto_objetivo:.0f}   cumple: {'SI' if rto == rto and rto <= o.rto_objetivo else 'NO'}")
    print(f"p50/p95/max_ms_antes         {pct(lat_a, 50):.0f} / {pct(lat_a, 95):.0f} / {max(lat_a or [0]):.0f}")
    print(f"p50/p95/max_ms_desde_t0      {pct(lat_d, 50):.0f} / {pct(lat_d, 95):.0f} / {max(lat_d or [0]):.0f}")
    print(f"confirmados (pedido_id)      {o.csv}.confirmados")
    if fact:
        for nombre, grupo in (("antes", [f for f in fact if f[0] < o.t0]), ("desde_t0", [f for f in fact if f[0] >= o.t0])):
            cod = {}
            for f in grupo:
                cod[f[1]] = cod.get(f[1], 0) + 1
            ms = [f[2] for f in grupo]
            print(f"factura_{nombre:<9} codigos {cod or '-'}  p50/p95/max_ms {pct(ms, 50):.0f} / {pct(ms, 95):.0f} / {max(ms or [0]):.0f}")


if __name__ == "__main__":
    main()
