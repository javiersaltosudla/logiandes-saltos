"""Trazas distribuidas y correlacion de registros (Proyecto Final).

- OpenTelemetry (SDK de Python) con exportacion OTLP/HTTP al colector de la plataforma
  (OTEL_EXPORTER_OTLP_ENDPOINT, por defecto http://otel-collector.monitoreo.svc.cluster.local:4318).
- Propagacion W3C Trace Context (cabecera "traceparent"): entra por HTTP desde el borde y sale por
  RabbitMQ en las cabeceras de cada mensaje.
- El outbox guarda el contexto de la traza en la columna "contexto" (sql/12-trazas.sql). La columna
  toma su valor por defecto de la variable de sesion logiandes.traceparent, que el servicio fija con
  set_config(..., true) dentro de la misma transaccion: asi las funciones SQL de la SAGA
  (crear_pedido, procesar) no cambian y cada mensaje que escriben lleva la traza que lo origino.
- Muestreo: OTEL_TRACES_SAMPLER=parentbased_traceidratio y OTEL_TRACES_SAMPLER_ARG (0.1 = 10 %).
  "parentbased" respeta la decision del llamante: una solicitud que llega con traceparent ...-01
  (muestreada) se traza completa a traves de toda la SAGA.
- Cada linea de registro lleva trace_id=<32 hex> span_id=<16 hex> (o "-" si no hay traza): Loki las
  indexa y Grafana enlaza el registro con la traza en Tempo.
Si el SDK no esta instalado o OTEL_SDK_DISABLED=true, todo sigue funcionando sin trazas.
"""
import logging
import os
from contextlib import contextmanager

try:
    from opentelemetry import context as otel_context
    from opentelemetry import trace
    from opentelemetry.propagate import extract, inject
    from opentelemetry.trace import SpanKind, Status, StatusCode
    DISPONIBLE = True
except ImportError:  # pragma: no cover - imagen sin las dependencias de trazas
    DISPONIBLE = False

_tracer = None


def nombre_servicio(proceso, servicio):
    """Nombre del servicio en las trazas: el mismo que el despliegue de Kubernetes."""
    if os.environ.get("OTEL_SERVICE_NAME"):
        return os.environ["OTEL_SERVICE_NAME"]
    if proceso == "api":
        return "pedidos-api"
    if proceso == "consulta":
        return "facturacion-consulta"
    if proceso == "relevo":
        return f"{servicio}-relevo"
    return "orquestador" if servicio == "pedidos" else servicio


def iniciar(proceso, servicio):
    """Configura el proveedor de trazas una sola vez por proceso."""
    global _tracer
    if not DISPONIBLE or os.environ.get("OTEL_SDK_DISABLED", "").lower() == "true":
        return
    from opentelemetry.exporter.otlp.proto.http.trace_exporter import OTLPSpanExporter
    from opentelemetry.sdk.resources import Resource
    from opentelemetry.sdk.trace import TracerProvider
    from opentelemetry.sdk.trace.export import BatchSpanProcessor

    recurso = Resource.create({"service.name": nombre_servicio(proceso, servicio),
                               "service.namespace": "logiandes",
                               "deployment.environment": os.environ.get("ENTORNO", "dev")})
    proveedor = TracerProvider(resource=recurso)  # muestreador desde OTEL_TRACES_SAMPLER(_ARG)
    base = os.environ.get("OTEL_EXPORTER_OTLP_ENDPOINT",
                          "http://otel-collector.monitoreo.svc.cluster.local:4318").rstrip("/")
    proveedor.add_span_processor(BatchSpanProcessor(OTLPSpanExporter(endpoint=f"{base}/v1/traces", timeout=5)))
    trace.set_tracer_provider(proveedor)
    _tracer = trace.get_tracer("logiandes")


class _SinTraza:
    """Sustituto cuando no hay SDK: mismo uso que un span, sin efecto."""
    def set_attribute(self, *a):
        pass

    def set_status(self, *a):
        pass

    def record_exception(self, *a):
        pass


@contextmanager
def span(nombre, tipo="INTERNAL", padre=None, atributos=None):
    """Abre un span. padre: diccionario de cabeceras (traceparent) del que se extrae el contexto."""
    if _tracer is None:
        yield _SinTraza()
        return
    ctx = extract(padre) if padre else None
    kind = getattr(SpanKind, tipo, SpanKind.INTERNAL)
    # start_as_current_span registra la excepcion y marca el span como error si el bloque falla.
    with _tracer.start_as_current_span(nombre, context=ctx, kind=kind, attributes=atributos or {}) as s:
        yield s


def error(s, motivo):
    """Marca el span como error (respuestas 5xx, mensajes a la DLQ)."""
    if _tracer is not None and not isinstance(s, _SinTraza):
        s.set_status(Status(StatusCode.ERROR, motivo[:200]))


def cabeceras():
    """Contexto actual como cabeceras W3C ({"traceparent": "00-...-01"}) para HTTP o AMQP."""
    if _tracer is None:
        return {}
    c = {}
    inject(c)
    return c


def traceparent():
    """traceparent del span actual (o cadena vacia): se guarda en el outbox."""
    return cabeceras().get("traceparent", "")


def fijar_en_transaccion(conexion):
    """Deja el traceparent actual en la variable de sesion de la transaccion en curso: los INSERT del
    outbox lo toman como valor por defecto de la columna contexto."""
    tp = traceparent()
    if tp:
        conexion.execute("SELECT set_config('logiandes.traceparent', %s, true)", (tp,))


@contextmanager
def contexto_de(cabeceras_entrada):
    """Activa como contexto actual el que viene en unas cabeceras (sin abrir un span nuevo)."""
    if _tracer is None or not cabeceras_entrada:
        yield
        return
    token = otel_context.attach(extract(cabeceras_entrada))
    try:
        yield
    finally:
        otel_context.detach(token)


class FiltroTraza(logging.Filter):
    """Agrega trace_id y span_id a cada registro (para Loki y la correlacion con Tempo)."""
    def filter(self, registro):
        registro.trace_id, registro.span_id = "-", "-"
        if _tracer is not None:
            ctx = trace.get_current_span().get_span_context()
            if ctx.is_valid:
                registro.trace_id = format(ctx.trace_id, "032x")
                registro.span_id = format(ctx.span_id, "016x")
        return True
