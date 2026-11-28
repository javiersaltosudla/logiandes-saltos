# ADR-0004: Desacoplar la ingesta GPS y la facturación mediante colas gestionadas

Estado: Aceptado
Fecha: AAAA-MM-DD

## Contexto
En la versión actual, 650 vehículos escriben directamente en la base de datos. Al reconectarse llegan ráfagas que saturan la base y provocan fallas en cascada en el portal (FMEA: RPN 168). La emisión de facturas depende de forma síncrona del SRI, que tiene caídas esporádicas (RPN 50). Características: fiabilidad de escrituras (99,99 % de eventos persistidos) y disponibilidad de pedidos (SLO 99,9 %).

## Alternativas consideradas
1. Mantener la escritura síncrona y escalar la base verticalmente - (+) sin componentes nuevos; (-) no absorbe ráfagas y el SLO de pedidos queda atado al SRI.
2. Broker autogestionado (RabbitMQ o Kafka en EC2) - (+) portable y de código abierto; (-) un clúster más que operar y asegurar con 6 personas.
3. Cola gestionada Amazon SQS con cola de mensajes fallidos (DLQ) - (+) sin servidores que operar y escala con la ráfaga; (-) dependencia del proveedor y semántica de entrega al menos una vez, que exige consumidores idempotentes.

## Decisión
Adoptaremos Amazon SQS con DLQ para los eventos de flota y para las solicitudes de comprobante. La API de ingesta responde 202 al publicar en la cola. La facturación usa el patrón outbox: la solicitud se guarda primero en la base transaccional y después se publica en la cola. Los consumidores son idempotentes (clave de idempotencia por evento o comprobante), usan reintentos con backoff exponencial y jitter, y protegen la llamada al SRI con un circuit breaker.

## Consecuencias
(+) Las ráfagas se convierten en cola (backpressure) en lugar de en saturación de la base.
(+) Una caída del SRI retrasa la autorización de comprobantes sin afectar la creación de pedidos.
(-) Hay consistencia eventual: la posición y el estado del comprobante se actualizan con algunos segundos de retraso (cubierto por el SLO de frescura).
(-) Es necesario vigilar la antigüedad del mensaje más antiguo y el tamaño de la DLQ.

## Cumplimiento
- Alarma si el mensaje más antiguo de la cola de eventos supera 30 s (SLO de frescura) o si la DLQ tiene más de 0 mensajes.
- Prueba de carga que reproduce una reconexión masiva (650 vehículos con 10 min de eventos acumulados): la base de rastreo no supera el 70 % de CPU y no se pierden eventos.
