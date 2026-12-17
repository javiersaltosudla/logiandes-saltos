"""Relevo del outbox (Paso 3): publica los mensajes pendientes con confirmacion de publicacion.
Uso:  SERVICIO=pedidos python -m logiandes.relevo   (tambien credito y despacho)

Cada hilo toma un lote con SELECT ... FOR UPDATE SKIP LOCKED (varios hilos o replicas no publican
la misma fila a la vez), publica cada mensaje con mandatory=True en un canal en modo confirmacion
y marca enviado_en SOLO de los mensajes que el broker confirmo. Si el relevo cae despues de publicar
y antes de marcar, el mensaje se publicara otra vez con el mismo message_id: la entrega resultante
es «al menos una vez» y la deduplicacion la hacen los consumidores idempotentes.

Tarea 7: puerto de salud (salud.py). "/listo" responde 200 mientras al menos un hilo tiene un canal
abierto con RabbitMQ.
"""
import json
import threading
import time

from pika.exceptions import AMQPError, NackError, UnroutableError

from . import config, db, salud
from .bus import conectar, log, propiedades

HILOS = int(config.env("RELEVO_HILOS", "4"))
LOTE = int(config.env("RELEVO_LOTE", "50"))
PAUSA = float(config.env("RELEVO_PAUSA", "0.2"))
total = {"publicados": 0, "rechazados": 0}
bloqueo = threading.Lock()
canales_abiertos = set()  # hilos con canal abierto (para la sonda /listo)


def anotar_canal(numero, abierto):
    with bloqueo:
        (canales_abiertos.add if abierto else canales_abiertos.discard)(numero)
        n = len(canales_abiertos)
    salud.marcar(n > 0, f"{n}/{HILOS} hilos con canal abierto")


def hilo(numero):
    base = db.conectar()
    conexion = canal = None
    while True:
        if canal is None or canal.is_closed:
            try:
                if conexion is not None and conexion.is_open:
                    conexion.close()
            except Exception:  # noqa: BLE001
                pass
            try:
                conexion = conectar()
                canal = conexion.channel()
                canal.confirm_delivery()  # cada basic_publish espera el ack (o nack) del broker
                anotar_canal(numero, True)
            except (AMQPError, OSError) as e:
                log.warning("relevo %s: no se pudo abrir el canal (%s)", numero, e.__class__.__name__)
                anotar_canal(numero, False)
                canal = None
                time.sleep(2)
                continue
        enviados, filas = [], []
        try:
            with base.transaction():
                filas = base.execute(
                    "SELECT id, exchange, clave, tipo, version, correlacion, payload FROM outbox "
                    "WHERE enviado_en IS NULL ORDER BY creado_en LIMIT %s FOR UPDATE SKIP LOCKED", (LOTE,)).fetchall()
                for (mid, exchange, clave, tipo, version, correlacion, payload) in filas:
                    try:
                        canal.basic_publish(exchange, clave, json.dumps(payload).encode(),
                                            propiedades(mid, tipo, version, correlacion, config.SERVICIO),
                                            mandatory=True)
                        enviados.append(mid)
                    except (UnroutableError, NackError) as e:
                        # El broker no acepto el mensaje (sin cola destino o cola llena): queda pendiente.
                        base.execute("UPDATE outbox SET intentos = intentos + 1 WHERE id = %s", (mid,))
                        with bloqueo:
                            total["rechazados"] += 1
                        log.error("publicacion no confirmada %s %s: %s", tipo, mid, e.__class__.__name__)
                        break
                    except (AMQPError, OSError) as e:
                        log.warning("relevo %s: conexion perdida (%s); se marcan %s confirmados", numero,
                                    e.__class__.__name__, len(enviados))
                        anotar_canal(numero, False)
                        canal = None
                        break
                if enviados:
                    base.execute("UPDATE outbox SET enviado_en = clock_timestamp() WHERE id = ANY(%s)", (enviados,))
            with bloqueo:
                total["publicados"] += len(enviados)
        except Exception as e:  # noqa: BLE001 - base caida: se reconecta y no se marca nada
            log.warning("relevo %s: error de base (%s); reconectando", numero, str(e).splitlines()[0])
            try:
                base.close()
            except Exception:  # noqa: BLE001
                pass
            base = db.conectar()
            time.sleep(1)
        if not filas:
            # Sin pendientes: espera atendiendo la conexion (heartbeats) en lugar de dormir a ciegas.
            try:
                if conexion is not None and conexion.is_open:
                    conexion.process_data_events(time_limit=PAUSA)
                else:
                    time.sleep(PAUSA)
            except (AMQPError, OSError):
                anotar_canal(numero, False)
                canal = None


def estadisticas():
    while True:
        time.sleep(15)
        log.info("relevo publicados=%s no_confirmados=%s", total["publicados"], total["rechazados"])


if __name__ == "__main__":
    log.info("relevo del outbox de %s con %s hilos (lote %s)", config.SERVICIO, HILOS, LOTE)
    salud.iniciar()
    for n in range(HILOS):
        threading.Thread(target=hilo, args=(n,), daemon=True).start()
    estadisticas()
