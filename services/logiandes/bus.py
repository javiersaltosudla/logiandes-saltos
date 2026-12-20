"""Acceso a RabbitMQ: conexion al cluster con TLS, publicacion con confirmacion y registro."""
import json
import logging
import random
import time
import warnings

import pika
from pika.exceptions import AMQPError

from . import config
from .trazas import FiltroTraza

# Proyecto Final: cada linea lleva trace_id y span_id (Loki enlaza el registro con su traza en Tempo).
logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s " + config.SERVICIO +
                    " trace_id=%(trace_id)s span_id=%(span_id)s %(message)s")
for _h in logging.getLogger().handlers:
    _h.addFilter(FiltroTraza())
log = logging.getLogger("logiandes")
warnings.filterwarnings("ignore", message="BlockingConnection is deprecated")

# Versiones de esquema que entiende cada consumidor (catalogo: services/catalogo/).
VERSIONES_SOPORTADAS = {1}

# Campos obligatorios de "datos" por tipo de mensaje (version 1 del catalogo).
CAMPOS = {
    "PedidoCreado": ["pedido_id", "cliente", "destino", "total"],
    "PedidoConfirmado": ["pedido_id", "cliente", "destino", "total", "vehiculo"],
    "PedidoCancelado": ["pedido_id", "cliente", "motivo", "compensado"],
    "ReservarCupo": ["pedido_id", "cliente", "monto"],
    "LiberarCupo": ["pedido_id", "cliente", "monto"],
    "CupoReservado": ["pedido_id", "cliente", "monto"],
    "CupoRechazado": ["pedido_id", "cliente", "monto", "disponible"],
    "CupoLiberado": ["pedido_id", "cliente", "monto"],
    "AsignarVehiculo": ["pedido_id", "destino"],
    "VehiculoAsignado": ["pedido_id", "vehiculo", "destino"],
    "VehiculoNoDisponible": ["pedido_id", "destino", "motivo"],
}


class ErrorPermanente(Exception):
    """El mensaje nunca podra procesarse (mal formado, version o tipo desconocido): va a la DLQ."""


class ErrorTransitorio(Exception):
    """Falla temporal (base de datos o SRI no disponibles): se reintenta con espera creciente."""


def conectar():
    """Conecta a algun nodo disponible del cluster; reintenta indefinidamente con espera acotada."""
    espera = 1
    while True:
        parametros = config.parametros_amqp()
        random.shuffle(parametros)  # reparte las conexiones entre los tres nodos
        try:
            conexion = pika.BlockingConnection(parametros)
            nodo = getattr(getattr(conexion, "_impl", None), "params", None)
            log.info("conectado a RabbitMQ %s", getattr(nodo, "host", "?"))
            return conexion
        except (AMQPError, OSError) as e:
            log.warning("sin conexion a RabbitMQ (%s); reintento en %s s", e.__class__.__name__, espera)
            time.sleep(espera)
            espera = min(espera * 2, 15)


def propiedades(message_id, tipo, version, correlacion, origen, encabezados=None):
    return pika.BasicProperties(
        message_id=str(message_id), type=tipo, app_id=origen, correlation_id=str(correlacion),
        content_type="application/json", delivery_mode=2,  # persistente
        timestamp=int(time.time()), headers={"version": version, **(encabezados or {})})


def validar(cuerpo, props):
    """Comprueba el sobre {id_evento, tipo, version, origen, fecha, correlacion, datos}."""
    try:
        sobre = json.loads(cuerpo)
    except (ValueError, UnicodeDecodeError) as e:
        raise ErrorPermanente(f"JSON invalido: {e}") from e
    if not isinstance(sobre, dict):
        raise ErrorPermanente("el sobre no es un objeto JSON")
    for campo in ("id_evento", "tipo", "version", "datos"):
        if campo not in sobre:
            raise ErrorPermanente(f"falta el campo {campo}")
    if props.message_id != str(sobre["id_evento"]):
        raise ErrorPermanente("message_id distinto de id_evento")
    if sobre["version"] not in VERSIONES_SOPORTADAS:
        raise ErrorPermanente(f"version de esquema no soportada: {sobre['version']}")
    faltan = [c for c in CAMPOS.get(sobre["tipo"], ["?"]) if c not in sobre["datos"]]
    if sobre["tipo"] not in CAMPOS or faltan:
        raise ErrorPermanente(f"tipo {sobre['tipo']} desconocido o datos incompletos {faltan}")
    return sobre
