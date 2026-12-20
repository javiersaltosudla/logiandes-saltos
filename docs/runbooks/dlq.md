# Runbook: mensajes en una DLQ

**Qué significa.** Un consumidor apartó uno o más mensajes en `<cola>.dlq` porque el error fue
permanente (mensaje inválido) o porque superó los reintentos. Cada mensaje es **un paso de negocio que no
ocurrió**: una factura, una notificación, una reserva de crédito o un despacho.

## 1. Confirmar
1. Panel *Mensajes en las DLQ*: qué cola y cuántos.
2. Registros del consumidor: `{namespace="logiandes", app="<servicio>"} |= "DLQ"`; el `trace_id` lleva a
   la traza completa del pedido.
3. Consola de RabbitMQ (`ssh -N -L 15671:localhost:15671 logiandes-mq1`, https://localhost:15671), vhost `logiandes`, cola `*.dlq`:
   ver la cabecera `x-death` y el motivo.

## 2. Acciones
- **Error permanente** (datos inválidos): corregir el dato en origen; el mensaje no se reprocesa a ciegas.
- **Error transitorio que agotó reintentos** (base o servicio caído): una vez sano el destino, mover los
  mensajes de vuelta a la cola principal con la función *Move messages* (plugin shovel) de la interfaz.
  Los consumidores son idempotentes (tabla `mensajes_procesados`), así que reprocesar no duplica facturas.
- Comprobar después: `services/scripts/verificar.sh` (facturas = pedidos confirmados, sin duplicados).
