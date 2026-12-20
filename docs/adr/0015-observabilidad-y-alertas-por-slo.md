# ADR-0015: Observabilidad con métricas, registros y trazas correlacionados, y alertas por consumo del presupuesto de error

Estado: Aceptado
Fecha: 2026-12-19

## Contexto
Hasta la Tarea 7 la plataforma tenía métricas (Prometheus y Grafana) pero no registros centralizados ni
trazas, y ninguna alerta. Para operar con el SLO de la API de pedidos de la Tarea 1 (99,9 % en 30 días,
p95 < 400 ms) hacen falta tres cosas: saber cuánto presupuesto de error queda, recibir una alerta cuando
se gasta demasiado rápido y, ante un pedido lento o fallido, seguirlo de punta a punta a través de la
SAGA asíncrona (pedidos → RabbitMQ → orquestador → crédito → despacho → facturación → notificaciones).

Restricciones: tres nodos k3s de 2 vCPU y 8 GiB; sin servicios gestionados de observabilidad; todo
reproducible con Helm en versiones fijas.

## Alternativas consideradas
1. **Alertas por umbral fijo** (por ejemplo, error > 1 % durante 5 min) - (+) Simple. (-) Avisa de picos
   breves que no ponen en riesgo el SLO y calla ante una degradación lenta que sí lo agota.
2. **Alertas por tasa de consumo del presupuesto con ventanas múltiples** (SRE Workbook, cap. 5) -
   (+) Avisa en proporción al riesgo para el SLO: una ventana larga da significancia y una corta hace que la
   alerta se apague pronto al terminar el problema. (-) Más reglas y requiere un histograma con un límite
   en 400 ms.
3. **Trazas con instrumentación automática de un agente** - (+) Sin tocar código. (-) No propaga el contexto
   a través del outbox (la publicación ocurre en otro proceso, el relevo, minutos después a veces).
4. **Trazas con el SDK de OpenTelemetry e instrumentación manual + contexto guardado en el outbox** -
   (+) La traza cruza la base de datos y el broker sin cortes. (-) Más código en los servicios.

## Decisión
Adoptaremos las alternativas 2 y 4.
- **Métricas:** kube-prometheus-stack 96.2.2 con Alertmanager. SLI tomado del proxy de Istio del gateway
  (`reporter="source"`), es decir, después del WAF y tal como lo vive el cliente; histograma con un
  límite en 400 ms (`sidecar.istio.io/statsHistogramBuckets`).
- **Alertas:** `page` cuando la tasa de consumo supera 14,4 en 1 h y en 5 min (2 % del presupuesto en 1 h);
  `ticket` cuando supera 6 en 6 h y en 30 min (5 % en 6 h), para disponibilidad y latencia; más DLQ con
  mensajes y colas acumuladas. Cada alerta enlaza su runbook (`docs/runbooks/`).
- **Trazas:** SDK de OpenTelemetry (Python), OTLP al colector 0.160 y de ahí a Tempo 2.9. Contexto W3C
  `traceparent`; el servicio lo guarda en la columna `outbox.contexto` dentro de la misma transacción y el
  relevo lo pone en las cabeceras AMQP; cada consumidor lo extrae. Muestreo del 10 % respetando la decisión
  del padre (una solicitud con `traceparent ...-01` se traza completa).
- **Registros:** Alloy 1.23 lleva los registros de los pods a Loki 3.6 (modo monolítico). Cada línea de los
  servicios incluye `trace_id` y `span_id`: Grafana enlaza registro → traza y traza → registros.
- **Capa de datos:** spans CLIENT de las consultas principales (p95 por consulta vía spanmetrics) y
  `pg_stat_statements` para el detalle dentro del servidor.
- Todo el estado de observabilidad (Prometheus, Grafana, Alertmanager, Loki, Tempo) vive en k8s3.

## Consecuencias
(+) El tablero muestra presupuesto restante, consumo y su causa probable (colas, réplicas, WAF, base).
(+) Un pedido se sigue desde el borde hasta la factura con un solo `trace_id`.
(-) k8s3 concentra la observabilidad: si cae, se pierde visibilidad (no servicio). Riesgo aceptado en el
laboratorio; en producción, almacenamiento de objetos para Loki/Tempo y Prometheus con réplicas.
(-) El muestreo del 10 % no ve todas las solicitudes lentas; el SLI sale de las métricas, no de las trazas.
(-) Sin notificadores reales (correo, PagerDuty) en el laboratorio: las alertas se ven en Alertmanager.
