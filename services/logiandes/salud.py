"""Puerto de salud para las sondas de Kubernetes (Tarea 7). Lo usan los consumidores, los relevos
y la API de pedidos. Uso desde el codigo:

    from . import salud
    salud.iniciar()            # levanta el servidor en PUERTO_SALUD (8081 por defecto)
    salud.marcar(True)         # el componente ya puede trabajar (conectado a sus dependencias)
    salud.marcar(False)        # perdio una dependencia: deja de estar "listo"

GET /vivo   -> 200 mientras el proceso responde. NO consulta PostgreSQL ni RabbitMQ: si una
               dependencia externa cae, reiniciar el contenedor no la arregla y solo agrega
               reinicios en cascada (sonda de vida = livenessProbe y startupProbe).
GET /listo  -> 200 si el componente esta conectado y trabajando; 503 si no (readinessProbe).
"""
import json
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from . import config
from .bus import log

_estado = {"listo": False, "detalle": "iniciando"}
_bloqueo = threading.Lock()


def marcar(listo, detalle=""):
    with _bloqueo:
        if _estado["listo"] != listo:
            log.info("salud: %s %s", "LISTO" if listo else "NO LISTO", detalle)
        _estado["listo"], _estado["detalle"] = bool(listo), detalle


def listo():
    with _bloqueo:
        return _estado["listo"], _estado["detalle"]


class _Sondas(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def _responder(self, codigo, datos):
        cuerpo = json.dumps(datos).encode()
        self.send_response(codigo)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(cuerpo)))
        self.end_headers()
        self.wfile.write(cuerpo)

    def do_GET(self):
        if self.path == "/vivo":
            return self._responder(200, {"vivo": True})
        if self.path == "/listo":
            ok, detalle = listo()
            return self._responder(200 if ok else 503, {"listo": ok, "detalle": detalle})
        return self._responder(404, {"error": "no encontrado"})

    def log_message(self, formato, *args):
        pass


def iniciar(puerto=None):
    puerto = int(puerto or config.env("PUERTO_SALUD", "8081"))
    servidor = ThreadingHTTPServer(("0.0.0.0", puerto), _Sondas)
    threading.Thread(target=servidor.serve_forever, daemon=True, name="salud").start()
    log.info("sondas de salud en :%s (/vivo y /listo)", puerto)
