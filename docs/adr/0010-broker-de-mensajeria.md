# ADR-0010: Broker de mensajería: RabbitMQ 4.x con colas de quórum

Estado: Aceptado (reemplaza la elección de Amazon SQS del ADR-0004; se mantienen la DLQ, el outbox y los consumidores idempotentes)
Fecha: 2026-12-12

## Contexto
El ADR-0004 eligió Amazon SQS para desacoplar la ingesta y la facturación. La Tarea 5 implementa la integración entre servicios con publicación/suscripción, comandos dirigidos, reintentos con espera, colas de mensajes fallidos por dominio y una SAGA. Los mismos servicios se desplegarán en Kubernetes con malla de servicios (Tarea 6) y se escalarán por longitud de cola con KEDA (Tarea 7).

El volumen del flujo de pedidos es de decenas de miles de mensajes al día, muy por debajo de la capacidad de un clúster de tres nodos.

## Alternativas consideradas
1. **Amazon SQS + SNS (ADR-0004)** - (+) Sin servidores que operar. (-) El enrutamiento por tema requiere combinar SNS y SQS. El reintento con espera por mensaje y la DLQ por dominio se arman con varias piezas. No es portable al clúster Kubernetes de las tareas siguientes.
2. **Apache Kafka** - (+) Registro retenido y reprocesable, y gran rendimiento. (-) Los reintentos y la DLQ deben implementarse en la aplicación. Su operación es más costosa y su modelo de registro particionado no aporta nada a un flujo de trabajo con comandos y compensaciones.
3. **RabbitMQ 4.x con colas de quórum** - (+) Enrutamiento nativo (exchanges topic y direct), DLX, `delivery-limit` contra mensajes venenosos, TTL para reintentos y confirmaciones de publicación. Las colas de quórum replican cada mensaje en tres nodos con Raft. Es portable y de código abierto. (-) Es un clúster más que operar y asegurar.

## Decisión
Se usa **RabbitMQ 4.4** (imagen oficial `rabbitmq:4.4.1-management`) en un clúster de tres nodos, solo con colas de quórum (`default_queue_type = quorum`).

- La topología se define como código en `messaging/definiciones/` y se importa con `rabbitmqctl import_definitions`.
- AMQP solo con TLS (5671) y consola solo con HTTPS (15671).
- Un usuario por servicio, con permisos `configure ^$` y permisos de tópico por dominio.
- Prometheus vigila las DLQ.

Kafka queda como alternativa documentada para la telemetría GPS masiva si LogiAndes decide conservar y reprocesar el historial.

## Consecuencias
(+) El mismo broker sirve a la Tarea 6 (Kubernetes, RabbitMQ Cluster Operator) y a la Tarea 7 (escalador `rabbitmq` de KEDA).
(+) Un nodo caído no detiene el flujo: las colas siguen con 2 de 3 miembros (mayoría).
(-) La operación (versiones, certificados, cookie de Erlang) queda en manos del equipo. En producción conviene evaluar Amazon MQ for RabbitMQ.
(-) En el laboratorio los tres nodos están en dos zonas (mq1 y mq3 en us-east-1a): perder esa zona deja al clúster sin quórum. En producción se usarían tres zonas.
(-) La distribución de Erlang entre nodos (25672) no está cifrada; queda limitada por security groups a los tres nodos y es un riesgo residual a resolver con `inter_node_tls`.

## Cumplimiento
- `rabbitmqctl list_queues name type` solo muestra colas `quorum` con 3 miembros.
- La alerta `MensajesEnDLQ` de Prometheus está activa.
- `probar-permisos.py` pasa todas sus pruebas.

## Verificación (Proyecto Final, 2026-12-20)
- Las colas de quórum absorbieron sin pérdidas un consumidor detenido 5 min (~13 000 mensajes en
  `q.facturacion`) y la rampa a 150 pedidos/s (hasta 49 873 mensajes en `q.credito`); las seis DLQ
  terminaron en 0.
- Al eliminar a la fuerza un consumidor en pleno vaciado, RabbitMQ reentregó los mensajes sin confirmar y
  la idempotencia descartó los repetidos (10 en facturación).
