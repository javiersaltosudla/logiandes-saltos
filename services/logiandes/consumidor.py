"""Consumidor idempotente generico de LogiAndes (orquestador, credito, despacho, rastreo,
facturacion y notificaciones). Uso:  SERVICIO=facturacion python -m logiandes.consumidor

Garantias que implementa (Paso 2 y Paso 3 de la Tarea 5):
  - confirmacion manual (ack) solo DESPUES de confirmar la transaccion en PostgreSQL;
  - prefetch acotado (PREFETCH, por defecto 20 mensajes sin confirmar por consumidor);
  - idempotencia: el message_id se registra en mensajes_procesados en la MISMA transaccion que
    el efecto de negocio; un duplicado se descarta y queda registrado en la tabla duplicados;
  - errores transitorios: copia a la cola de espera q.X.reintento.{5s,30s,2m} y ack del original;
    tras el tercer reintento, rechazo sin reencolar -> DLX -> q.X.dlq;
  - errores permanentes (mensaje venenoso): rechazo sin reencolar -> DLQ de inmediato;
  - errores inesperados: rechazo con reencolado; la cola de quorum cuenta las entregas y al superar
    el delivery-limit (5) envia el mensaje a la DLQ.

Proyecto Final: el consumidor continua la traza que llega en la cabecera traceparent del mensaje
(span CONSUMER "procesar <tipo>", con un span CLIENT para la transaccion en PostgreSQL). Antes de
llamar a procesar() fija logiandes.traceparent en la transaccion: los comandos y eventos que la SAGA
escribe en el outbox llevan la misma traza.

Tarea 7: puerto de salud (salud.py) para las sondas de Kubernetes. "/listo" responde 200 solo
mientras el consumidor esta suscrito a su cola. Con KEDA, facturacion y notificaciones pueden
quedar en cero replicas; al apagarse una replica, los mensajes sin ack vuelven a la cola y los
procesa otra (entrega al menos una vez + idempotencia).
"""
import random
import threading
import time

import pika
import psycopg
from pika.exceptions import AMQPError
from psycopg.types.json import Jsonb

from . import config, db, salud, trazas
from .bus import ErrorPermanente, ErrorTransitorio, conectar, log, validar

COLAS = {"pedidos": "q.saga-pedidos", "credito": "q.credito", "despacho": "q.despacho",
         "rastreo": "q.rastreo", "facturacion": "q.facturacion", "notificaciones": "q.notificaciones"}
COLA = config.env("COLA", COLAS.get(config.SERVICIO, ""))
PREFETCH = int(config.env("PREFETCH", "20"))
# Probabilidad (%) de una falla transitoria simulada del sistema externo (SRI en facturacion).
FALLA_PCT = float(config.env("FALLA_TRANSITORIA_PCT", "0"))
ESPERAS = ["5s", "30s", "2m"]

# Errores de la base que nunca se resolveran reintentando (tipo o datos invalidos, SAGA inexistente).
PERMANENTES_PG = (psycopg.errors.InvalidParameterValue, psycopg.errors.NoDataFound,
                  psycopg.errors.DataError, psycopg.errors.RaiseException)
TRANSITORIOS_PG = (psycopg.OperationalError, psycopg.errors.SerializationFailure,
                   psycopg.errors.DeadlockDetected, psycopg.errors.LockNotAvailable)

contadores = {"procesados": 0, "duplicados": 0, "reintentos": 0, "dlq": 0, "reencolados": 0}


class Consumidor:
    def __init__(self):
        self.db = db.conectar()

    # -- Efecto de negocio + idempotencia en UNA transaccion ------------------------------------
    def aplicar(self, sobre, props, redelivered):
        mid, tipo = props.message_id, sobre["tipo"]
        with trazas.span("SELECT procesar", "CLIENT", atributos={
                "db.system": "postgresql", "db.operation": "procesar", "db.name": f"svc_{config.SERVICIO}"}), \
                self.db.transaction():
            trazas.fijar_en_transaccion(self.db)
            nuevo = self.db.execute(
                "INSERT INTO mensajes_procesados (message_id, tipo, cola) VALUES (%s, %s, %s) "
                "ON CONFLICT (message_id) DO NOTHING", (mid, tipo, COLA)).rowcount
            if nuevo == 0:  # duplicado: no se repite el efecto
                self.db.execute("INSERT INTO duplicados (message_id, tipo, redelivered) VALUES (%s, %s, %s)",
                                (mid, tipo, bool(redelivered)))
                return None
            return self.db.execute("SELECT procesar(%s, %s, %s)", (mid, tipo, Jsonb(sobre["datos"]))).fetchone()[0]

    # -- Reintento con espera: copia confirmada a la cola de espera y ack del original ----------
    def reintentar(self, canal, metodo, props, cuerpo, motivo):
        intentos = int((props.headers or {}).get("x-reintentos", 0))
        if intentos >= len(ESPERAS):
            log.warning("DLQ message_id=%s tipo=%s: agotados %s reintentos (%s)", props.message_id, props.type,
                        intentos, motivo)
            contadores["dlq"] += 1
            canal.basic_reject(metodo.delivery_tag, requeue=False)
            return
        destino = f"{COLA}.reintento.{ESPERAS[intentos]}"
        encabezados = dict(props.headers or {})
        encabezados.update({"x-reintentos": intentos + 1, "x-ultimo-error": motivo[:200]})
        copia = pika.BasicProperties(
            message_id=props.message_id, type=props.type, app_id=props.app_id,
            correlation_id=props.correlation_id, content_type=props.content_type, delivery_mode=2,
            timestamp=props.timestamp, headers=encabezados)
        # El canal esta en modo confirmacion: basic_publish espera el ack del broker (o lanza excepcion).
        canal.basic_publish("logiandes.reintentos", destino, cuerpo, copia, mandatory=True)
        canal.basic_ack(metodo.delivery_tag)
        contadores["reintentos"] += 1
        log.info("REINTENTO %s/%s en %s message_id=%s tipo=%s (%s)", intentos + 1, len(ESPERAS),
                 ESPERAS[intentos], props.message_id, props.type, motivo)

    def al_recibir(self, canal, metodo, props, cuerpo):
        entrada = {k: v for k, v in (props.headers or {}).items() if k in ("traceparent", "tracestate")}
        with trazas.span(f"procesar {props.type}", "CONSUMER", padre=entrada or None, atributos={
                "messaging.system": "rabbitmq", "messaging.destination.name": COLA,
                "messaging.message.id": str(props.message_id),
                "logiandes.pedido_id": str(props.correlation_id)}) as s:
            self.s = s
            self._al_recibir(canal, metodo, props, cuerpo)

    def _al_recibir(self, canal, metodo, props, cuerpo):
        try:
            sobre = validar(cuerpo, props)
            if sobre["datos"].get("simular_error_inesperado"):
                raise RuntimeError("error inesperado simulado (prueba del delivery-limit)")
            if FALLA_PCT and random.random() * 100 < FALLA_PCT:
                raise ErrorTransitorio("sistema externo no disponible (falla simulada)")
            resultado = self.aplicar(sobre, props, metodo.redelivered)
            canal.basic_ack(metodo.delivery_tag)  # ack solo despues del COMMIT
            if resultado is None:
                contadores["duplicados"] += 1
                log.info("DUPLICADO descartado message_id=%s tipo=%s redelivered=%s", props.message_id,
                         props.type, metodo.redelivered)
            else:
                contadores["procesados"] += 1
                if config.SERVICIO == "pedidos" and resultado not in ("PENDIENTE->CUPO_RESERVADO",
                                                                     "CUPO_RESERVADO->CONFIRMADO"):
                    log.info("SAGA pedido=%s %s por %s", sobre["datos"].get("pedido_id"), resultado, props.type)
        except ErrorPermanente as e:
            trazas.error(self.s, f"DLQ: {e}")
            contadores["dlq"] += 1
            log.warning("VENENOSO -> DLQ message_id=%s tipo=%s: %s", props.message_id, props.type, e)
            canal.basic_reject(metodo.delivery_tag, requeue=False)
        except PERMANENTES_PG as e:
            trazas.error(self.s, "DLQ: error de negocio")
            contadores["dlq"] += 1
            log.warning("ERROR DE NEGOCIO -> DLQ message_id=%s tipo=%s: %s", props.message_id, props.type,
                        str(e).splitlines()[0])
            canal.basic_reject(metodo.delivery_tag, requeue=False)
        except ErrorTransitorio as e:
            trazas.error(self.s, f"reintento: {e}")
            self.reintentar(canal, metodo, props, cuerpo, str(e))
        except TRANSITORIOS_PG as e:
            if isinstance(e, psycopg.OperationalError) or self.db.closed:
                self.db.close()
                self.db = db.conectar()
            self.reintentar(canal, metodo, props, cuerpo, f"PostgreSQL: {str(e).splitlines()[0]}")
        except AMQPError:
            raise  # la conexion al broker se cayo: el mensaje sin ack vuelve a la cola
        except Exception as e:  # noqa: BLE001 - cualquier otro error cuenta para el delivery-limit
            contadores["reencolados"] += 1
            log.error("ERROR INESPERADO message_id=%s tipo=%s entrega=%s: %s", props.message_id, props.type,
                      (props.headers or {}).get("x-delivery-count", 0), e)
            canal.basic_reject(metodo.delivery_tag, requeue=True)

    def ejecutar(self):
        log.info("consumidor de %s (prefetch=%s, falla simulada=%s%%)", COLA, PREFETCH, FALLA_PCT)
        while True:
            conexion = conectar()
            try:
                canal = conexion.channel()
                canal.confirm_delivery()
                canal.basic_qos(prefetch_count=PREFETCH)
                canal.basic_consume(COLA, self.al_recibir, auto_ack=False)
                salud.marcar(True, f"suscrito a {COLA}")
                canal.start_consuming()
            except (AMQPError, OSError) as e:
                salud.marcar(False, f"sin conexion con RabbitMQ ({e.__class__.__name__})")
                log.warning("conexion con RabbitMQ perdida (%s); reconectando", e.__class__.__name__)
                try:
                    conexion.close()
                except Exception:  # noqa: BLE001
                    pass
                time.sleep(2)


def estadisticas():
    while True:
        time.sleep(15)
        log.info("estadisticas %s", " ".join(f"{k}={v}" for k, v in contadores.items()))


if __name__ == "__main__":
    if not COLA:
        raise SystemExit(f"Servicio desconocido: {config.SERVICIO}")
    salud.iniciar()  # Tarea 7: primero las sondas, para que startupProbe vea el proceso vivo
    trazas.iniciar("consumidor", config.SERVICIO)
    threading.Thread(target=estadisticas, daemon=True).start()
    if config.SERVICIO == "facturacion" and config.env("PUERTO_CONSULTA", ""):
        # Tarea 6 (compatibilidad): en la Tarea 7 la consulta corre en su propio despliegue
        # (facturacion-consulta, python -m logiandes.consulta) para que el consumidor pueda escalar a cero.
        from . import consulta
        consulta.iniciar(int(config.env("PUERTO_CONSULTA")))
    Consumidor().ejecutar()
