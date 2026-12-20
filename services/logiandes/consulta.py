"""API interna de consulta de facturas (Tarea 6).
Tarea 7: corre en su propio despliegue (facturacion-consulta):  SERVICIO=facturacion python -m logiandes.consulta
El consumidor de facturacion puede escalar a cero con KEDA; esta API sincrona no, porque pedidos-api
la llama en linea (GET /api/pedidos/<id>/factura). Por compatibilidad, el consumidor todavia puede
levantarla en un hilo si existe PUERTO_CONSULTA.

GET /facturas/<pedido_id>  -> facturas emitidas para el pedido
GET /healthz

No tiene autenticacion propia a proposito: la protege la malla de servicios. Con mTLS estricto
solo acepta conexiones de pods de la malla, y la AuthorizationPolicy de facturacion solo permite
la identidad cluster.local/ns/logiandes/sa/pedidos-api. Cualquier otro llamante recibe 403 o la
conexion se corta antes de llegar aqui.
"""
import json
import re
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import psycopg

from . import config, trazas
from .bus import log


class Consulta(BaseHTTPRequestHandler):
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
        m = re.fullmatch(r"/facturas/(\d+)", self.path)
        if not m:
            return self.responder(404, {"error": "no encontrado"})
        entrada = {k.lower(): v for k, v in self.headers.items()}
        try:
            with trazas.span("GET /facturas/{id}", "SERVER", padre=entrada), \
                    psycopg.connect(config.conninfo_pg(), autocommit=True) as c:
                filas = c.execute("SELECT numero, total, emitida_en FROM facturas WHERE pedido_id = %s ORDER BY id",
                                  (int(m.group(1)),)).fetchall()
        except psycopg.Error as e:
            log.warning("consulta de facturas fallida: %s", str(e).splitlines()[0])
            return self.responder(503, {"error": "base de datos no disponible"})
        return self.responder(200, {"pedido_id": int(m.group(1)),
                                    "facturas": [{"numero": f[0], "total": f[1], "emitida_en": f[2]} for f in filas]})

    def log_message(self, formato, *args):
        pass


def iniciar(puerto):
    servidor = ThreadingHTTPServer(("0.0.0.0", puerto), Consulta)
    threading.Thread(target=servidor.serve_forever, daemon=True).start()
    log.info("consulta de facturas escuchando en :%s", puerto)


if __name__ == "__main__":
    puerto = int(config.env("PUERTO_CONSULTA", "8080"))
    trazas.iniciar("consulta", config.SERVICIO)
    servidor = ThreadingHTTPServer(("0.0.0.0", puerto), Consulta)
    log.info("consulta de facturas escuchando en :%s", puerto)
    servidor.serve_forever()
