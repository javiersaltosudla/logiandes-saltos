# ADR-0015: Observabilidad con métricas, registros y trazas correlacionados, y alertas por consumo del presupuesto de error

Estado: Aceptado; verificado en el Proyecto Final (ver «Verificación»)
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

## Cumplimiento
- `make test` comprueba las reglas del SLO cargadas, la serie del SLI, los objetivos de RabbitMQ, líneas en
  Loki y los spans de la traza del pedido de prueba en Tempo.
- `chaos/alerta-demo.sh` dispara la alerta de quema rápida con ventanas cortas y registra la línea de tiempo.
- El tablero «LogiAndes - Operacion» se instala desde `observability/grafana/` (código versionado).

## Verificación (Proyecto Final, 2026-12-20)
- Con 5 % de errores 503 (50 veces el ritmo sostenible), la alerta de demostración se disparó a los
  124 s y se resolvió 51 s después de retirar la falla.
- Un pedido real se siguió en una traza de 26 spans de 8 servicios, cruzando el outbox y RabbitMQ, y desde
  su línea de registro en Loki se llega a la traza.
- Hallazgo 1: en la rampa, el tablero marcó un p95 de ~95 ms mientras k6 midió 663 ms de extremo a extremo.
  El SLI se toma en el proxy de Istio del gateway, **después** del TLS y del WAF de Nginx, así que no ve el
  tiempo de esas etapas ni la espera en un nodo saturado: la frase «tal como lo vive el cliente» de la
  decisión resultó inexacta. Mejora: medir también la latencia en el NLB o con una sonda externa (R-28).
- Hallazgo 2: tras horas de carga, Tempo se quedó sin memoria (OOMKilled en bucle con 1 GiB) al cerrar un
  bloque grande y dejó de recibir trazas; lo detectó `make test`, no una alerta. Límite subido a 2 GiB
  (`observability/valores/tempo.yaml`); conviene alertar sobre reinicios de los componentes de observabilidad.
- Hallazgo 3: el disco de Prometheus (local-path) se creó en k8s1 antes de fijar la observabilidad en
  k8s3 y el pod quedó en `Pending`; hay que etiquetar k8s3 antes de instalar kube-prometheus-stack.
