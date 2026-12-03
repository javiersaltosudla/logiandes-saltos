#!/usr/bin/env python3
"""Generador de carga de LogiAndes (Tarea 3).

Inserta registros con un identificador secuencial en prueba_failover a una tasa fija y anota,
por cada escritura CONFIRMADA por la base (ACK), la hora, el identificador y la latencia.
El ultimo identificador confirmado se guarda en ultimo_ack_<experimento>.txt.

Si la conexion falla (por ejemplo, durante la conmutacion por error), registra el error,
se reconecta al punto de acceso de lectura-escritura y reintenta el MISMO identificador.

Conexion: variables PG* de libpq (PGHOST, PGPORT, PGDATABASE, PGUSER, PGPASSWORD,
PGSSLMODE, PGSSLROOTCERT). Ejemplo en data/README.md.

Uso: python3 generador.py --experimento async-1 [--tasa 20] [--duracion 0] [--salida resultados]
"""
import argparse
import os
import sys
import time
from datetime import datetime, timezone

import psycopg


def iso(t):
    return datetime.fromtimestamp(t, timezone.utc).isoformat(timespec="milliseconds")


def conectar():
    # tcp_user_timeout y keepalives detectan rapido una conexion muerta (nodo caido).
    return psycopg.connect(
        autocommit=True,
        connect_timeout=2,
        keepalives=1,
        keepalives_idle=2,
        keepalives_interval=1,
        keepalives_count=2,
        tcp_user_timeout=4000,
        application_name="generador-logiandes",
    )


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--experimento", required=True, help="Nombre del experimento, por ejemplo async-1 o sync-1")
    p.add_argument("--tasa", type=float, default=20.0, help="Escrituras por segundo (por defecto 20)")
    p.add_argument("--duracion", type=float, default=0.0, help="Segundos de ejecucion; 0 = hasta Ctrl+C")
    p.add_argument("--salida", default="resultados", help="Carpeta de resultados")
    a = p.parse_args()

    os.makedirs(a.salida, exist_ok=True)
    f_ack = open(os.path.join(a.salida, f"acks_{a.experimento}.csv"), "a", buffering=1)
    f_err = open(os.path.join(a.salida, f"errores_{a.experimento}.csv"), "a", buffering=1)
    ruta_ultimo = os.path.join(a.salida, f"ultimo_ack_{a.experimento}.txt")
    if f_ack.tell() == 0:
        f_ack.write("epoch,hora_utc,id,latencia_ms\n")
    if f_err.tell() == 0:
        f_err.write("epoch,hora_utc,id,error\n")

    intervalo = 1.0 / a.tasa
    inicio = time.time()
    siguiente = inicio
    ident = 1
    conn = None
    acks_seg = errores_seg = 0
    ultimo_reporte = int(inicio)

    print(f"Generador: experimento={a.experimento} tasa={a.tasa}/s destino={os.environ.get('PGHOST')}:{os.environ.get('PGPORT', '5432')}")
    try:
        while not (a.duracion and time.time() - inicio >= a.duracion):
            try:
                if conn is None or conn.closed:
                    conn = conectar()
                t0 = time.perf_counter()
                conn.execute(
                    "INSERT INTO prueba_failover (experimento, id) VALUES (%s, %s) ON CONFLICT DO NOTHING",
                    (a.experimento, ident),
                )
                lat_ms = (time.perf_counter() - t0) * 1000.0
                t_ack = time.time()
                f_ack.write(f"{t_ack:.6f},{iso(t_ack)},{ident},{lat_ms:.3f}\n")
                with open(ruta_ultimo + ".tmp", "w") as u:
                    u.write(f"{ident}\n")
                os.replace(ruta_ultimo + ".tmp", ruta_ultimo)
                ident += 1
                acks_seg += 1
            except psycopg.Error as e:
                t_err = time.time()
                msg = str(e).strip().splitlines()[0].replace(",", ";") if str(e).strip() else type(e).__name__
                f_err.write(f"{t_err:.6f},{iso(t_err)},{ident},{msg}\n")
                errores_seg += 1
                try:
                    if conn is not None:
                        conn.close()
                except Exception:
                    pass
                conn = None
                time.sleep(0.2)
                continue

            ahora = time.time()
            if int(ahora) != ultimo_reporte:
                print(f"{iso(ahora)[11:19]} acks/s={acks_seg:3d} errores/s={errores_seg:3d} ultimo_id={ident - 1}")
                sys.stdout.flush()
                acks_seg = errores_seg = 0
                ultimo_reporte = int(ahora)

            siguiente += intervalo
            espera = siguiente - time.time()
            if espera > 0:
                time.sleep(espera)
            else:
                siguiente = time.time()
    except KeyboardInterrupt:
        pass
    finally:
        print(f"\nFin. Ultimo identificador confirmado: {ident - 1}")


if __name__ == "__main__":
    main()
