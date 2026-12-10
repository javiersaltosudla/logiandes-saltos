#!/usr/bin/env python3
"""Genera messaging/definiciones/topologia.json: la topologia de mensajeria de LogiAndes como codigo.

Se ejecuta en WSL (solo biblioteca estandar) cada vez que cambia el catalogo:
    python3 messaging/definiciones/generar.py
El JSON resultante se importa en el cluster con «rabbitmqctl import_definitions» y se versiona en Git.
No contiene usuarios ni contrasenas: esos se crean con messaging/scripts/configurar-cluster.sh.

Topologia (vhost «logiandes»):
  logiandes.eventos    (topic)  hechos de dominio: pedido.*, credito.*, despacho.*
  logiandes.comandos   (topic)  ordenes del orquestador: credito.*, despacho.*
  logiandes.reintentos (direct) copia del mensaje hacia la cola de espera q.X.reintento.{5s,30s,2m}
  logiandes.reentrega  (direct) al vencer la espera, el mensaje vuelve a su cola q.X
  logiandes.dlx        (direct) mensajes fallidos hacia la DLQ de su dominio q.X.dlq
"""
import json
from pathlib import Path

VHOST = "logiandes"

# Cola de negocio -> (exchange, claves de enrutamiento)
COLAS = {
    "q.saga-pedidos": ("logiandes.eventos", ["credito.*", "despacho.*"]),
    "q.credito": ("logiandes.comandos", ["credito.*"]),
    "q.despacho": ("logiandes.comandos", ["despacho.*"]),
    "q.rastreo": ("logiandes.eventos", ["pedido.*", "despacho.vehiculo-asignado"]),
    "q.facturacion": ("logiandes.eventos", ["pedido.confirmado"]),
    "q.notificaciones": ("logiandes.eventos", ["pedido.confirmado", "pedido.cancelado"]),
}

# Esperas crecientes para errores transitorios (sufijo -> milisegundos).
REINTENTOS = {"5s": 5_000, "30s": 30_000, "2m": 120_000}

DELIVERY_LIMIT = 5          # entregas fallidas antes de enviar a la DLQ (mensajes venenosos)
MAX_LENGTH = 200_000        # tope de mensajes por cola (requerido por el dead-lettering at-least-once)


def quorum(nombre):
    return {"name": nombre, "vhost": VHOST, "durable": True, "auto_delete": False,
            "arguments": {"x-queue-type": "quorum"}}


def exchange(nombre, tipo):
    return {"name": nombre, "vhost": VHOST, "type": tipo, "durable": True,
            "auto_delete": False, "internal": False, "arguments": {}}


def binding(origen, destino, clave):
    return {"source": origen, "vhost": VHOST, "destination": destino,
            "destination_type": "queue", "routing_key": clave, "arguments": {}}


def politica(nombre, patron, definicion, prioridad=10):
    return {"vhost": VHOST, "name": nombre, "pattern": patron, "apply-to": "quorum_queues",
            "priority": prioridad, "definition": definicion}


def generar():
    exchanges = [exchange("logiandes.eventos", "topic"), exchange("logiandes.comandos", "topic"),
                 exchange("logiandes.reintentos", "direct"), exchange("logiandes.reentrega", "direct"),
                 exchange("logiandes.dlx", "direct")]
    queues, bindings, policies = [], [], []

    for cola, (origen, claves) in COLAS.items():
        dominio = cola.split(".", 1)[1]
        queues.append(quorum(cola))
        bindings += [binding(origen, cola, c) for c in claves]

        # DLQ del dominio: recibe lo rechazado sin reintento y lo que supera el delivery-limit.
        queues.append(quorum(f"{cola}.dlq"))
        bindings.append(binding("logiandes.dlx", f"{cola}.dlq", cola))

        # Colas de espera: el consumidor publica alli la copia y al vencer el TTL vuelve a la cola.
        for sufijo in REINTENTOS:
            espera = f"{cola}.reintento.{sufijo}"
            queues.append(quorum(espera))
            bindings.append(binding("logiandes.reintentos", espera, espera))
            bindings.append(binding("logiandes.reentrega", cola, espera))

        # Una politica por cola de negocio: la DLQ propia exige su clave de enrutamiento.
        policies.append(politica(
            f"negocio-{dominio}", "^" + cola.replace(".", r"\.") + "$",
            {"delivery-limit": DELIVERY_LIMIT,
             "dead-letter-exchange": "logiandes.dlx",
             "dead-letter-routing-key": cola,
             "dead-letter-strategy": "at-least-once",
             "overflow": "reject-publish",
             "max-length": MAX_LENGTH}))

    for sufijo, ms in REINTENTOS.items():
        policies.append(politica(
            f"reintento-{sufijo}", r"^q\.[a-z-]+\.reintento\." + sufijo + "$",
            {"message-ttl": ms,
             "dead-letter-exchange": "logiandes.reentrega",
             "dead-letter-strategy": "at-least-once",
             "overflow": "reject-publish",
             "max-length": MAX_LENGTH}))

    policies.append(politica("dlq", r"^q\.[a-z-]+\.dlq$",
                             {"max-length": MAX_LENGTH, "overflow": "reject-publish"}))

    return {"rabbitmq_version": "4.4.1", "vhosts": [{"name": VHOST}],
            "exchanges": exchanges, "queues": queues, "bindings": bindings, "policies": policies}


if __name__ == "__main__":
    destino = Path(__file__).with_name("topologia.json")
    datos = generar()
    destino.write_text(json.dumps(datos, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"{destino}: {len(datos['exchanges'])} exchanges, {len(datos['queues'])} colas, "
          f"{len(datos['bindings'])} bindings, {len(datos['policies'])} politicas")
