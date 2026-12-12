#!/usr/bin/env python3
"""Matriz de permisos de RabbitMQ (Paso 1): cada prueba se ejecuta con la cuenta indicada y se
compara con el resultado esperado. Se ejecuta en un contenedor de app-1 al que se le pasan las
contrasenas por variables de entorno (ver la propuesta). No deja mensajes en las colas de negocio.
"""
import os
import socket
import ssl
import sys
import warnings

warnings.filterwarnings("ignore", message="BlockingConnection is deprecated")

import pika
from pika.exceptions import AMQPError, ChannelClosedByBroker, ProbableAuthenticationError

sys.path.insert(0, "/app")
HOSTS = os.environ.get("MQ_HOSTS", "10.0.21.40,10.0.22.40,10.0.21.41").split(",")
HOST = HOSTS[0]
CA = os.environ.get("MQ_CA", "/certs/ca.crt")


def conexion(usuario, clave, contexto=None):
    contexto = contexto or ssl.create_default_context(cafile=CA)
    return pika.BlockingConnection(pika.ConnectionParameters(
        host=HOST, port=5671, virtual_host="logiandes", credentials=pika.PlainCredentials(usuario, clave),
        ssl_options=pika.SSLOptions(contexto, server_hostname=HOST), connection_attempts=1, socket_timeout=5))


def clave_de(servicio):
    return os.environ.get(f"MQ_PASS_{servicio.upper()}", "")


def operacion(usuario, accion):
    c = conexion(usuario, clave_de(usuario.replace("svc-", "")))
    try:
        canal = c.channel()
        canal.confirm_delivery()
        accion(canal)
        return "PERMITIDO"
    except ChannelClosedByBroker as e:
        return f"DENEGADO ({e.reply_code} {e.reply_text.split(' - ')[0]})"
    finally:
        if c.is_open:
            c.close()


def publicar(exchange, clave):
    return lambda canal: canal.basic_publish(exchange, clave, b"{}", pika.BasicProperties(delivery_mode=2))


PRUEBAS = [
    ("svc-pedidos", "publicar pedido.prueba.permisos en logiandes.eventos", publicar("logiandes.eventos", "pedido.prueba.permisos"), "PERMITIDO"),
    ("svc-pedidos", "publicar credito.cupo-reservado (clave de otro dominio)", publicar("logiandes.eventos", "credito.cupo-reservado"), "DENEGADO"),
    ("svc-credito", "publicar en logiandes.comandos (solo el orquestador)", publicar("logiandes.comandos", "credito.reservar-cupo"), "DENEGADO"),
    ("svc-rastreo", "publicar en logiandes.eventos (solo consume)", publicar("logiandes.eventos", "pedido.creado"), "DENEGADO"),
    ("svc-facturacion", "leer q.facturacion (declaracion pasiva)", lambda ch: ch.queue_declare("q.facturacion", passive=True), "PERMITIDO"),
    ("svc-facturacion", "consumir q.credito (cola de otro servicio)", lambda ch: ch.basic_consume("q.credito", lambda *a: None), "DENEGADO"),
    ("svc-notificaciones", "declarar una cola nueva (configure)", lambda ch: ch.queue_declare("q.nueva", durable=True), "DENEGADO"),
    ("svc-despacho", "borrar la cola q.despacho (configure)", lambda ch: ch.queue_delete("q.despacho"), "DENEGADO"),
]


def main():
    filas = []
    for usuario, descripcion, accion, esperado in PRUEBAS:
        try:
            obtenido = operacion(usuario, accion)
        except (AMQPError, OSError) as e:
            obtenido = f"ERROR {e.__class__.__name__}"
        filas.append((usuario, descripcion, esperado, obtenido, "OK" if obtenido.startswith(esperado) else "REVISAR"))

    try:
        conexion("guest", "guest").close()
        r = "PERMITIDO"
    except ProbableAuthenticationError:
        r = "DENEGADO (autenticacion)"
    except (AMQPError, OSError) as e:
        r = f"DENEGADO ({e.__class__.__name__})"
    filas.append(("guest", "conectarse con guest/guest", "DENEGADO", r, "OK" if r.startswith("DENEGADO") else "REVISAR"))

    s = socket.socket()
    s.settimeout(3)
    r = "ABIERTO" if s.connect_ex((HOST, 5672)) == 0 else "CERRADO"
    s.close()
    filas.append(("-", "puerto 5672 sin TLS", "CERRADO", r, "OK" if r == "CERRADO" else "REVISAR"))

    try:
        conexion("svc-pedidos", clave_de("pedidos"), ssl.create_default_context()).close()  # sin la CA de LogiAndes
        r = "ACEPTADO"
    except (AMQPError, OSError) as e:
        r = f"RECHAZADO ({e.__class__.__name__})"
    filas.append(("svc-pedidos", "TLS sin confiar en la CA de LogiAndes", "RECHAZADO", r, "OK" if r.startswith("RECHAZADO") else "REVISAR"))

    ancho = [max(len(str(f[i])) for f in filas + [("Cuenta", "Prueba", "Esperado", "Obtenido", "")]) for i in range(5)]
    for f in [("Cuenta", "Prueba", "Esperado", "Obtenido", "")] + filas:
        print("  ".join(str(v).ljust(ancho[i]) for i, v in enumerate(f)))
    print(f"\n{sum(f[4] == 'OK' for f in filas)} de {len(filas)} pruebas con el resultado esperado")


if __name__ == "__main__":
    main()
