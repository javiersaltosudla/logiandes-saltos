"""Conexion a PostgreSQL (base propia del servicio, a traves del HAProxy de la Tarea 3)."""
import time

import psycopg

from . import config
from .bus import log


def conectar():
    """Conexion en modo autocommit; cada operacion de negocio abre su transaccion explicita."""
    espera = 1
    while True:
        try:
            return psycopg.connect(config.conninfo_pg(), autocommit=True)
        except psycopg.OperationalError as e:
            log.warning("sin conexion a PostgreSQL (%s); reintento en %s s", str(e).splitlines()[0], espera)
            time.sleep(espera)
            espera = min(espera * 2, 15)
