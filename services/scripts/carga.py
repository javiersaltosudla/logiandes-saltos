#!/usr/bin/env python3
"""Generador de carga sostenida contra la API de pedidos (Paso 5). Solo biblioteca estandar:
se ejecuta directamente en app-1.

  python3 carga.py --tasa 50 --duracion 300 --salida carga.csv

Mezcla de pedidos (semilla fija, reproducible):
  85 % clientes con cupo y destinos con cobertura      -> CONFIRMADO
  10 % destino Galapagos (sin cobertura de despacho)    -> compensacion: LiberarCupo -> CANCELADO
   5 % clientes CLI-RIESGO-xx sin cupo de credito        -> CANCELADO sin compensacion
"""
import argparse
import csv
import json
import queue
import random
import threading
import time
import urllib.error
import urllib.request

DESTINOS = ["Quito", "Guayaquil", "Cuenca", "Loja", "Manta", "Ambato"]


def pedido(azar):
    r = azar.random()
    if r < 0.10:
        cliente, destino = "CLI-%04d" % azar.randint(1, 500), "Galapagos"
    elif r < 0.15:
        cliente, destino = "CLI-RIESGO-%02d" % azar.randint(1, 5), azar.choice(DESTINOS)
    else:
        cliente, destino = "CLI-%04d" % azar.randint(1, 500), azar.choice(DESTINOS)
    return {"cliente": cliente, "destino": destino, "total": round(azar.uniform(10, 500), 2)}


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--url", default="http://127.0.0.1:8000/pedidos")
    p.add_argument("--tasa", type=float, default=50, help="pedidos por segundo")
    p.add_argument("--duracion", type=int, default=300, help="segundos")
    p.add_argument("--hilos", type=int, default=40)
    p.add_argument("--salida", default="carga.csv")
    p.add_argument("--semilla", type=int, default=2026)
    a = p.parse_args()

    azar, trabajos, resultados = random.Random(a.semilla), queue.Queue(), []
    bloqueo = threading.Lock()

    def trabajador():
        while True:
            item = trabajos.get()
            if item is None:
                return
            n, programado, datos = item
            inicio = time.time()
            estado, pedido_id = 0, ""
            try:
                req = urllib.request.Request(a.url, data=json.dumps(datos).encode(),
                                             headers={"Content-Type": "application/json"}, method="POST")
                with urllib.request.urlopen(req, timeout=10) as r:
                    estado, pedido_id = r.status, json.loads(r.read()).get("pedido_id", "")
            except urllib.error.HTTPError as e:
                estado = e.code
            except Exception:  # noqa: BLE001 - se registra como 0 (sin respuesta)
                estado = 0
            fin = time.time()
            with bloqueo:
                resultados.append((n, f"{programado:.3f}", f"{inicio:.3f}", round((fin - inicio) * 1000, 1),
                                   estado, pedido_id, datos["cliente"], datos["destino"], datos["total"]))

    hilos = [threading.Thread(target=trabajador, daemon=True) for _ in range(a.hilos)]
    for h in hilos:
        h.start()
    total = int(a.tasa * a.duracion)
    t0 = time.time()
    print(f"Inicio {time.strftime('%H:%M:%S')}: {total} pedidos a {a.tasa}/s durante {a.duracion} s", flush=True)
    for n in range(total):
        programado = t0 + n / a.tasa
        espera = programado - time.time()
        if espera > 0:
            time.sleep(espera)
        trabajos.put((n, programado, pedido(azar)))
        if n and n % int(a.tasa * 30) == 0:
            with bloqueo:
                ok = sum(1 for r in resultados if r[4] == 201)
            print(f"{time.strftime('%H:%M:%S')} t={time.time() - t0:5.0f}s enviados={n} creados={ok}", flush=True)
    for _ in hilos:
        trabajos.put(None)
    for h in hilos:
        h.join()
    with open(a.salida, "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["n", "programado", "inicio", "latencia_ms", "http", "pedido_id", "cliente", "destino", "total"])
        w.writerows(sorted(resultados))
    ok = [r for r in resultados if r[4] == 201]
    lat = sorted(r[3] for r in ok) or [0]
    print(f"Fin {time.strftime('%H:%M:%S')}: enviados={len(resultados)} creados(201)={len(ok)} "
          f"errores={len(resultados) - len(ok)} p50={lat[len(lat) // 2]} ms p95={lat[int(len(lat) * 0.95) - 1]} ms "
          f"duracion={time.time() - t0:.0f} s -> {a.salida}", flush=True)


if __name__ == "__main__":
    main()
