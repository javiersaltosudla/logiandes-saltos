# ADR-0004: Desacoplar la ingesta GPS y la facturación mediante colas gestionadas

Estado: Reemplazado parcialmente por ADR-0010 (2026-12-14): el broker pasa a ser RabbitMQ con colas de quórum; se mantienen la DLQ, el outbox y los consumidores idempotentes
Fecha: 2026-11-27

## Contexto
Las ráfagas de reconexión saturan la base y la facturación depende del SRI de forma síncrona.

## Alternativas consideradas
1. Escalar la base verticalmente - (+) sin componentes nuevos; (-) no absorbe ráfagas y el SLO de pedidos queda atado al SRI.
2. Broker autogestionado (RabbitMQ o Kafka) - (+) portable y de código abierto; (-) un clúster más que operar y asegurar.
3. Cola gestionada Amazon SQS con cola de mensajes fallidos (DLQ) - (+) sin servidores que operar y escala con la ráfaga; (-) dependencia del proveedor y semántica de entrega al menos una vez, que exige consumidores idempotentes.

## Decisión
Se adoptará SQS con DLQ, el patrón outbox en facturación y consumidores idempotentes.

## Consecuencias
(+) Las ráfagas se convierten en cola en lugar de en saturación de la base.
(+) Una caída del SRI no afecta los pedidos.
(-) Hay consistencia eventual y entrega al menos una vez.

## Cumplimiento
- Alarma si el mensaje más antiguo de la cola de eventos supera 30 s o si la DLQ tiene más de 0 mensajes.
- Prueba de reconexión sin pérdida de eventos.
