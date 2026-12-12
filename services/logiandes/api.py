"""API HTTP del servicio de pedidos (productor). Uso:  SERVICIO=pedidos python -m logiandes.api

POST /pedidos {"cliente": "CLI-0001", "destino": "Quito", "total": 120.5}
  -> una sola transaccion (funcion crear_pedido): pedido PENDIENTE + SAGA + PedidoCreado + ReservarCupo
     en el outbox. No hay escritura dual: la API nunca publica directamente en RabbitMQ.
GET  /pedidos/<id>  -> estado del pedido y de su SAGA
GET  /healthz
"""
import json
import re
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from psycopg_pool import ConnectionPool

from . import config
from .bus import log

pool = ConnectionPool(config.conninfo_pg(), min_size=2, max_size=int(config.env("API_POOL", "12")),
                      kwargs={"autocommit": True}, open=True,
                      # Prueba cada conexion antes de entregarla: HAProxy cierra las inactivas a los 30 min
                      check=ConnectionPool.check_connection)


class Manejador(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def responder(self, codigo, datos):
        cuerpo = json.dumps(datos, default=str).encode()
        self.send_response(codigo)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(cuerpo)))
        self.end_headers()
        self.wfile.write(cuerpo)

    def do_GET(self):
        if self.path == "/healthz":
            return self.responder(200, {"estado": "ok"})
        m = re.fullmatch(r"/pedidos/(\d+)", self.path)
        if not m:
            return self.responder(404, {"error": "no encontrado"})
        with pool.connection() as c:
            fila = c.execute(
                "SELECT p.id, p.cliente, p.destino, p.total, p.estado, p.motivo, s.estado, s.vehiculo "
                "FROM pedidos p JOIN saga_pedido s ON s.pedido_id = p.id WHERE p.id = %s", (int(m.group(1)),)).fetchone()
            pasos = c.execute("SELECT coalesce(desde, '-') || ' -> ' || hacia || ' (' || evento || ')' "
                              "FROM saga_transiciones WHERE pedido_id = %s ORDER BY id", (int(m.group(1)),)).fetchall()
        if not fila:
            return self.responder(404, {"error": "pedido inexistente"})
        claves = ["pedido_id", "cliente", "destino", "total", "estado", "motivo", "saga", "vehiculo"]
        return self.responder(200, {**dict(zip(claves, fila)), "transiciones": [p[0] for p in pasos]})

    def do_POST(self):
        if self.path != "/pedidos":
            return self.responder(404, {"error": "no encontrado"})
        try:
            datos = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
            cliente, destino, total = str(datos["cliente"]), str(datos["destino"]), float(datos["total"])
            if total <= 0:
                raise ValueError("total debe ser positivo")
        except (KeyError, ValueError, TypeError) as e:
            return self.responder(400, {"error": f"solicitud invalida: {e}"})
        try:
            with pool.connection() as c:
                pedido = c.execute("SELECT crear_pedido(%s, %s, %s::numeric)", (cliente, destino, total)).fetchone()[0]
        except Exception as e:  # noqa: BLE001 - base no disponible: el cliente puede reintentar
            log.warning("no se pudo registrar el pedido: %s", str(e).splitlines()[0])
            return self.responder(503, {"error": "base de datos no disponible"})
        return self.responder(201, {"pedido_id": pedido, "estado": "PENDIENTE"})

    def log_message(self, formato, *args):
        pass


if __name__ == "__main__":
    puerto = int(config.env("API_PUERTO", "8000"))
    log.info("API de pedidos escuchando en :%s", puerto)
    ThreadingHTTPServer(("0.0.0.0", puerto), Manejador).serve_forever()
