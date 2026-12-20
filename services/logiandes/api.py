"""API HTTP del servicio de pedidos (productor). Uso:  SERVICIO=pedidos python -m logiandes.api

POST /pedidos {"cliente": "CLI-0001", "destino": "Quito", "total": 120.5,
               "direccion": "...", "observaciones": "..."}       (direccion y observaciones: opcionales)
  -> una sola transaccion (funcion crear_pedido): pedido PENDIENTE + SAGA + PedidoCreado + ReservarCupo
     en el outbox. No hay escritura dual: la API nunca publica directamente en RabbitMQ.
GET  /pedidos/<id>          -> estado del pedido y de su SAGA
GET  /pedidos/<id>/factura  -> facturas del pedido, consultadas al servicio de facturacion (Tarea 6)
GET  /healthz  (y /vivo)    -> sonda de vida: el proceso responde; no consulta la base
GET  /listo                -> sonda de preparacion: 200 si el ultimo ping a PostgreSQL funciono

Tarea 6: la API no valida el JWT. Lo valida el proxy de Istio que corre junto a ella
(RequestAuthentication + AuthorizationPolicy), que ademas copia en cabeceras la identidad del
llamante (x-jwt-sub, x-jwt-cliente, x-jwt-usuario). La API las registra en cada operacion y las
guarda en pedidos.creado_por (control de repudio). La llamada a facturacion sale por el proxy con
mTLS y la identidad de la cuenta de servicio pedidos-api.

Proyecto Final (trazas): cada solicitud abre un span SERVER que continua el traceparent recibido
(borde -> proxy de Istio -> API). Dentro de la transaccion de crear_pedido el traceparent queda en la
variable de sesion logiandes.traceparent y el outbox lo guarda (sql/12-trazas.sql): el relevo y los
consumidores continuan la MISMA traza a traves de RabbitMQ. Las consultas principales a PostgreSQL
tienen su propio span CLIENT (db.system=postgresql): de ahi sale el p95 de la capa de datos.

Tarea 7 (sondas y escalado):
  - el servidor HTTP abre el puerto solo despues de que el pool tiene sus conexiones minimas
    (pool.wait): mientras tanto la startupProbe falla y Kubernetes no envia trafico;
  - un hilo aparte hace "SELECT 1" cada PING_S segundos con una conexion PROPIA (no del pool): asi la
    readinessProbe no compite con las solicitudes y no se cae por un pool ocupado bajo carga;
  - API_POOL (conexiones maximas por replica) se fija en el despliegue: cada replica nueva que crea el
    HPA abre hasta API_POOL + 1 conexiones a PostgreSQL (max_connections = 100, ADR-0014).
"""
import json
import re
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import psycopg
from psycopg_pool import ConnectionPool

from . import config, trazas
from .bus import log

FACTURACION_URL = config.env("FACTURACION_URL", "http://facturacion.logiandes.svc.cluster.local:8080")
MAX_TEXTO = 500  # direccion y observaciones: texto libre acotado
PING_S = float(config.env("PING_S", "5"))
FALLAS_PARA_NO_LISTO = 3
estado = {"listo": False, "fallas": 0}

pool = ConnectionPool(config.conninfo_pg(), min_size=2, max_size=int(config.env("API_POOL", "12")),
                      kwargs={"autocommit": True}, open=True,
                      # Prueba cada conexion antes de entregarla: HAProxy cierra las inactivas a los 30 min
                      check=ConnectionPool.check_connection)


SONDAS = ("/healthz", "/vivo", "/listo")


def ruta_normalizada(ruta):
    """Nombre del span sin identificadores (baja cardinalidad en las metricas de trazas)."""
    return re.sub(r"/\d+", "/{id}", ruta.split("?")[0])


class Manejador(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def responder(self, codigo, datos):
        self.codigo = codigo
        cuerpo = json.dumps(datos, default=str).encode()
        self.send_response(codigo)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(cuerpo)))
        self.end_headers()
        self.wfile.write(cuerpo)

    def identidad(self):
        """Identidad del llamante que el proxy de Istio extrajo del JWT ya validado."""
        return {"sub": self.headers.get("x-jwt-sub", "-"), "cliente": self.headers.get("x-jwt-cliente", "-"),
                "usuario": self.headers.get("x-jwt-usuario", "-")}

    # -- Proyecto Final: un span SERVER por solicitud (las sondas no se trazan) ----------------------
    def _trazar(self, metodo, atender):
        if self.path in SONDAS:
            return atender()
        entrada = {k.lower(): v for k, v in self.headers.items()}
        nombre = f"{metodo} {ruta_normalizada(self.path)}"
        with trazas.span(nombre, "SERVER", padre=entrada,
                         atributos={"http.request.method": metodo, "url.path": self.path}) as s:
            self.codigo = 0
            atender()
            s.set_attribute("http.response.status_code", self.codigo)
            if self.codigo >= 500:
                trazas.error(s, f"HTTP {self.codigo}")

    def do_GET(self):
        return self._trazar("GET", self._get)

    def do_POST(self):
        return self._trazar("POST", self._post)

    def _get(self):
        if self.path in ("/healthz", "/vivo"):
            return self.responder(200, {"estado": "ok"})
        if self.path == "/listo":
            return self.responder(200 if estado["listo"] else 503, {"listo": estado["listo"]})
        m = re.fullmatch(r"/pedidos/(\d+)/factura", self.path)
        if m:
            return self.factura(int(m.group(1)))
        m = re.fullmatch(r"/pedidos/(\d+)", self.path)
        if not m:
            return self.responder(404, {"error": "no encontrado"})
        with trazas.span("SELECT pedido_y_saga", "CLIENT", atributos={
                "db.system": "postgresql", "db.operation": "SELECT", "db.name": "svc_pedidos"}), \
                pool.connection() as c:
            fila = c.execute(
                "SELECT p.id, p.cliente, p.destino, p.total, p.estado, p.motivo, s.estado, s.vehiculo "
                "FROM pedidos p JOIN saga_pedido s ON s.pedido_id = p.id WHERE p.id = %s", (int(m.group(1)),)).fetchone()
            pasos = c.execute("SELECT coalesce(desde, '-') || ' -> ' || hacia || ' (' || evento || ')' "
                              "FROM saga_transiciones WHERE pedido_id = %s ORDER BY id", (int(m.group(1)),)).fetchall()
        if not fila:
            return self.responder(404, {"error": "pedido inexistente"})
        claves = ["pedido_id", "cliente", "destino", "total", "estado", "motivo", "saga", "vehiculo"]
        return self.responder(200, {**dict(zip(claves, fila)), "transiciones": [p[0] for p in pasos]})

    def factura(self, pedido):
        """Llamada sincrona pedidos -> facturacion: la unica que la malla permite hacia facturacion."""
        try:
            solicitud = urllib.request.Request(f"{FACTURACION_URL}/facturas/{pedido}", headers=trazas.cabeceras())
            with urllib.request.urlopen(solicitud, timeout=3) as r:
                return self.responder(200, json.loads(r.read()))
        except urllib.error.HTTPError as e:
            return self.responder(e.code, {"error": f"facturacion respondio {e.code}"})
        except (urllib.error.URLError, TimeoutError, OSError) as e:
            log.warning("facturacion no disponible: %s", e)
            return self.responder(503, {"error": "facturacion no disponible"})

    def _post(self):
        if self.path != "/pedidos":
            return self.responder(404, {"error": "no encontrado"})
        try:
            datos = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
            cliente, destino, total = str(datos["cliente"]), str(datos["destino"]), float(datos["total"])
            direccion = str(datos.get("direccion", ""))[:MAX_TEXTO]
            observaciones = str(datos.get("observaciones", ""))[:MAX_TEXTO]
            if total <= 0:
                raise ValueError("total debe ser positivo")
        except (KeyError, ValueError, TypeError) as e:
            return self.responder(400, {"error": f"solicitud invalida: {e}"})
        quien = self.identidad()
        try:
            with trazas.span("SELECT crear_pedido", "CLIENT", atributos={
                    "db.system": "postgresql", "db.operation": "crear_pedido", "db.name": "svc_pedidos"}), \
                    pool.connection() as c, c.transaction():
                trazas.fijar_en_transaccion(c)  # el outbox guarda la traza (columna contexto)
                pedido = c.execute("SELECT crear_pedido(%s, %s, %s::numeric)", (cliente, destino, total)).fetchone()[0]
                c.execute("UPDATE pedidos SET direccion = %s, observaciones = %s, creado_por = %s WHERE id = %s",
                          (direccion, observaciones, f"{quien['usuario']}|{quien['cliente']}|{quien['sub']}", pedido))
        except Exception as e:  # noqa: BLE001 - base no disponible: el cliente puede reintentar
            log.warning("no se pudo registrar el pedido: %s", str(e).splitlines()[0])
            return self.responder(503, {"error": "base de datos no disponible"})
        log.info("pedido %s creado por usuario=%s cliente_oidc=%s sub=%s", pedido, quien["usuario"],
                 quien["cliente"], quien["sub"])
        return self.responder(201, {"pedido_id": pedido, "estado": "PENDIENTE"})

    def log_message(self, formato, *args):
        pass


def vigilar_base():
    """Ping periodico con una conexion propia; tras 3 fallas seguidas la replica deja de estar lista."""
    conexion = None
    while True:
        try:
            if conexion is None or conexion.closed:
                conexion = psycopg.connect(config.conninfo_pg(), autocommit=True)
            conexion.execute("SELECT 1")
            if not estado["listo"]:
                log.info("salud: LISTO (PostgreSQL responde)")
            estado.update(listo=True, fallas=0)
        except Exception as e:  # noqa: BLE001
            estado["fallas"] += 1
            if conexion is not None:
                conexion.close()
            conexion = None
            if estado["fallas"] >= FALLAS_PARA_NO_LISTO and estado["listo"]:
                estado["listo"] = False
                log.warning("salud: NO LISTO (%s fallas seguidas: %s)", estado["fallas"], str(e).splitlines()[0])
        time.sleep(PING_S)


if __name__ == "__main__":
    puerto = int(config.env("API_PUERTO", "8000"))
    trazas.iniciar("api", config.SERVICIO)
    pool.wait(timeout=60)  # sin base no se abre el puerto: la startupProbe sigue fallando
    estado["listo"] = True
    threading.Thread(target=vigilar_base, daemon=True, name="vigilar-base").start()
    log.info("API de pedidos escuchando en :%s (pool maximo %s)", puerto, pool.max_size)
    ThreadingHTTPServer(("0.0.0.0", puerto), Manejador).serve_forever()
