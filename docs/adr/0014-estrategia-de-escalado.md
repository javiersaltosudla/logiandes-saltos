# ADR-0014: Estrategia de escalado automático: HPA para la API y KEDA para los consumidores

Estado: Aceptado; modificado en el Proyecto Final (orquestador con KEDA; borde en ADR-0016)
Fecha: 2026-12-18

## Contexto
La demanda de LogiAndes no es constante: crece en noviembre y diciembre, varía a lo largo del día y tiene picos breves cuando un cliente corporativo carga cientos de pedidos de golpe. Hasta la Tarea 6 cada servicio tenía un número fijo de réplicas: sobredimensionar para el pico es caro y dimensionar para la media incumple el SLO de la API de pedidos (99,9 % de disponibilidad y p95 < 400 ms, Tarea 1) cuando llega el pico.

Los servicios no se comportan igual. La API de pedidos es **síncrona**: el cliente espera la respuesta y la carga se refleja en solicitudes por segundo y en CPU. Facturación, rastreo y notificaciones son **consumidores asíncronos** (Tarea 5): la carga se refleja en la longitud de su cola, no en solicitudes HTTP, y un mensaje puede esperar unos segundos sin incumplir su objetivo.

Restricciones del laboratorio: dos nodos k3s de 2 vCPU y 8 GiB (k8s1 y k8s2), sin Cluster Autoscaler; PostgreSQL con `max_connections = 100` para todos los servicios y Keycloak; Prometheus, Grafana y KEDA comparten los mismos nodos; el borde de la Tarea 6 (Nginx con WAF) es una réplica fija en k8s1.

## Alternativas consideradas
1. **Réplicas fijas dimensionadas para el pico** - (+) Simple, sin arranques en frío. (-) Paga el pico todo el año y no responde a un pico mayor que el previsto.
2. **HPA solo por CPU en todos los servicios** - (+) Usa metrics-server, sin componentes nuevos. (-) La CPU es una señal tardía para la API y una mala señal para los consumidores: un consumidor que espera a un sistema externo tiene poca CPU y la cola crece igual. El HPA no puede bajar a cero.
3. **HPA (CPU del contenedor + solicitudes/s) para la API y KEDA (longitud de cola) para los consumidores** - (+) Cada servicio escala con la métrica que mejor refleja su carga; KEDA permite cero réplicas en los consumidores que lo toleran. (-) Más componentes (Prometheus, Prometheus Adapter, KEDA) y arranques en frío.
4. **VPA en modo automático** - (+) Ajusta requests sin intervención. (-) Reinicia pods para aplicar cambios y no puede combinarse con el HPA sobre la misma métrica de CPU. Se usa el criterio, no la herramienta: los requests se fijan con mediciones.

## Decisión
Adoptaremos la alternativa 3.

| Servicio | Mecanismo | Mín. / máx. | Métrica y objetivo | Justificación |
|---|---|---|---|---|
| pedidos-api | HPA `autoscaling/v2` | 2 / 6 | CPU del contenedor `servicio` (ContainerResource) 60 % y 30 solicitudes/s por pod (Prometheus Adapter sobre `istio_requests_total`) | Síncrona: N+1 (2) para tolerar la caída de una réplica o de un nodo. Máximo 6 por CPU libre y por conexiones a PostgreSQL |
| facturación | KEDA, cola `q.facturacion` | 0 / 6 | 20 mensajes por réplica | Asíncrona; el SLO mide facturas emitidas dentro de un plazo, en el que cabe un arranque en frío |
| notificaciones | KEDA, cola `q.notificaciones` | 0 / 4 | 50 mensajes por réplica | Asíncrona y sin plazo estricto |
| rastreo | KEDA, cola `q.rastreo` | 1 / 4 | 100 mensajes por réplica; con estabilización (ajuste A4) | No baja a cero: su SLO (99 % de posiciones visibles en menos de 30 s) no tolera un arranque en frío en cada ráfaga |
| facturacion-consulta, orquestador, crédito, despacho, relevos | Réplicas fijas | 2 o 1 | - | Fuera del alcance de la tarea |
| PostgreSQL, RabbitMQ, Keycloak, borde | Sin autoescalado | - | - | Con estado o punto único de entrada |

- **Velocidad de escalado.** HPA de la API: subida inmediata (hasta duplicar o +4 pods cada 15 s) y bajada con ventana de estabilización de 300 s y como máximo -50 % por minuto. KEDA: `pollingInterval` 10 s, `cooldownPeriod` 120 s, `fallback` si no puede leer la cola 3 veces seguidas y, entre 1 y N réplicas, ventana de 120 s para bajar. Rastreo (ajuste A4): sube tras 30 s de recomendaciones altas, de a 2 réplicas cada 30 s, y baja con ventana de 300 s, de a 1 réplica por minuto.
- **Requests y limits con datos.** Se midieron con la carga media (50 pedidos/s durante 12 min: p95 de 91 ms y CPU máxima de un nodo del 67 %) y se calcularon con `scaling/dimensionar.py`: request de CPU = p95 del consumo; request de memoria = p95 × 1,15; límite de memoria = 2 × request; límite de CPU de 1 núcleo en la aplicación y de 0,5 a 1 núcleo en el sidecar. Para pedidos-api, request de CPU = costo de CPU por solicitud × 30 / 0,60, para que las dos métricas del HPA apunten al mismo punto de trabajo. Cada réplica de la API pide 105m de CPU y 88 MiB (aplicación + sidecar).
- **Sondas.** Todas las cargas tienen `startupProbe`, `readinessProbe` y `livenessProbe`. La de vida nunca consulta PostgreSQL ni RabbitMQ.
- **Separación de la consulta de facturas** en el despliegue `facturacion-consulta` (síncrono, 2 réplicas fijas), para que el consumidor de facturación pueda bajar a cero sin cortar `GET /api/pedidos/<id>/factura`.
- **Generador de carga.** Las pruebas pasan por el borde de la Tarea 6 (TLS, WAF y JWT). Solo la IP de app-1 queda exenta de la limitación de tasa por IP.

**Resultado de las pruebas (Pasos 4 y 5).** p95 y tasa de error medidos con k6, de extremo a extremo; entre paréntesis, el porcentaje de pedidos no atendidos contando los que k6 no pudo enviar por falta de usuarios virtuales. Tiempo de reacción con resolución de 15 s.

| Perfil | Réplicas mín./máx. (pedidos-api) | Tiempo de reacción | p95 | Tasa de error | ¿Oscilación? | Ajuste |
|---|---|---|---|---|---|---|
| Rampa (10 → 150/s) | 2 / 4 | 45 s (máx. en 198 s) | 2201 ms | 10,2 % (14 %) | No en la API | - |
| Pico (50 → 250/s) | 2 / 4 | 15 s (máx. en 61 s) | 1557 ms | 8,7 % (31 %) | No en la API; sí en rastreo (7 cambios) | - |
| Sostenida (100/s, 20 min) | 2 / 4 | 15 s (máx. en 15 s) | 796 ms | 0,0 % | No en la API; sí en rastreo (9 cambios) | - |
| Pico (tras ajuste) | 2 / 4 | 31 s (máx. en 46 s) | 1582 ms | 7,9 % (27 %) | No en la API; rastreo 3 cambios | A4 |

Arranque en frío de facturación (de 0 réplicas a factura emitida): 19 s (15 s hasta que KEDA detecta el mensaje y 4 s para crear e iniciar el pod).

**Hallazgos.**
1. El escalado de la API funcionó como se diseñó: pasó de 2 a 4 réplicas en 15 a 45 s, sin oscilación, con p95 en el pod de 121 a 199 ms y cero errores 5xx en todas las pruebas.
2. El primer cuello de botella es el borde. El gateway (Nginx con OWASP CRS), una réplica fija en k8s1, consumió 1,1 a 1,2 núcleos: k8s1 llegó al 100 % de CPU mientras k8s2 quedaba en 37 a 42 %. Por eso el p95 de extremo a extremo superó el SLO de 400 ms desde 100 pedidos/s (796 ms en la sostenida) y, en rampa y pico, hubo timeouts y tokens no obtenidos (Keycloak comparte el nodo).
3. El segundo cuello de botella es el orquestador de la SAGA (1 réplica): procesa unos 59 eventos/s y su límite es la latencia por evento, no la CPU (unos 120m). Su cola llegó a 44 262 eventos en la rampa (12,5 min para vaciarse) y a 71 766 en la sostenida (sin vaciarse 7 min después): los pedidos se aceptan, pero su confirmación y su factura se atrasan.
4. No hubo pods sin espacio en el clúster (los Pending fueron pods arrancando); caben 9 réplicas más de la API y PostgreSQL usó 50 de 100 conexiones con 100 pedidos/s.
5. Los consumidores ignoran SIGTERM (el proceso Python es el PID 1 del contenedor): cada réplica retirada sigue consumiendo hasta 30 s. No se pierden mensajes (sin confirmar vuelven a la cola).

**Ajuste adoptado (configuración final): A4, estabilizar rastreo.** Rastreo oscilaba porque su cola recibe ráfagas cortas y el HPA que KEDA crea por debajo seguía cada ráfaga. Con el A4 los cambios de sentido bajaron de 7 a 3 en el pico y el máximo de réplicas de 4 a 3; el costo fue una cola máxima mayor (431 → 956 mensajes) que igual se vació 11 s después de la carga, dentro del SLO de 30 s. Se descartaron A1 (bajar los objetivos del HPA agregaría réplicas a una API que no es el límite), A2 (la API no oscila) y A3 (facturación y notificaciones no se encendían y apagaban repetidamente). La configuración vigente es la de `scaling/` con el ajuste A4 activo en `scaling/kustomization.yaml`.

## Consecuencias
(+) La capacidad sigue a la demanda: a carga media corren 2 réplicas de la API, facturación y notificaciones bajan a cero sin trabajo y suben hasta 6 y 4 réplicas con carga.
(+) Las dos métricas del HPA se complementan: las solicitudes/s anticipan la subida (reacción de 15 s en el pico) y la CPU protege si cambia el costo de cada solicitud.
(+) Los requests reflejan consumos medidos y el presupuesto de conexiones a PostgreSQL quedó verificado.
(-) Un consumidor en cero tarda unos 19 s en procesar el primer mensaje.
(-) Escalar pods no agrega CPU ni alivia componentes fijos: con el borde en una réplica y el orquestador en una réplica, el SLO de p95 no se cumple desde 100 pedidos/s. Siguientes pasos: escalar el borde (2 o más réplicas en ambos nodos, detrás de un balanceador que conserve la IP del cliente), revisar el costo de la detección del WAF en nivel de paranoia 2, escalar el orquestador tras validar la concurrencia de la SAGA, escalar nodos (Cluster Autoscaler o Karpenter en producción) y manejar SIGTERM en los consumidores.
(-) Dependencias nuevas que operar: Prometheus, Prometheus Adapter y KEDA. Si el adaptador cae, el HPA sigue con la CPU; si KEDA no puede leer RabbitMQ, aplica el `fallback`.

## Cumplimiento
- Manifiestos: `scaling/hpa-pedidos-api.yaml`, `scaling/keda/*.yaml`, `scaling/ajustes/A4-estabilizar-rastreo.yaml`, `scaling/valores/prometheus-adapter.yaml`, `k8s/base/recursos/*.yaml`, `k8s/base/11-servicios.yaml` (sondas y sin `replicas` en los despliegues que escalan).
- Evidencias: `scaling/evidencias/dimensionamiento.csv`, `scaling/evidencias/arranque-en-frio-inicial.txt`, `load/resultados/*` (registro cada 15 s, resumen de k6, eventos y diagnósticos), tablero de Grafana «LogiAndes - Escalado» (`observability/grafana/`).
- Cada prueba se repite con `load/ejecutar.sh <perfil> <etiqueta>`.

## Actualización (Proyecto Final, 2026-12-19)
- El borde deja de ser una réplica fija en k8s1: 3 réplicas detrás de un NLB interno (ADR-0016).
- El orquestador de la SAGA, segundo cuello de botella de esta prueba, pasa a escalar con KEDA por la
  longitud de `q.saga-pedidos`, de 2 a 4 réplicas (`scaling/keda/orquestador.yaml`). Es seguro: cada evento
  bloquea la fila de su SAGA y los mensajes repetidos se descartan.
- Se agrega un tercer nodo (k8s3) y `PodDisruptionBudget` para pedidos-api, facturacion-consulta,
  orquestador y gateway.

## Verificación (Proyecto Final, 2026-12-20)
Rampa de 10 a 150 pedidos/s (20 min) con 7 min de observación (`load/resultados/rampa-pf-*`):

| Medida | Tarea 7 | Proyecto Final |
|---|---|---|
| Pedidos procesados / error | — / 10,2 % | 101 999 / 0 % (0 respuestas 5xx) |
| p95 de extremo a extremo (k6) | 2201 ms | 663 ms (p99 1282 ms) |
| Cola máxima del orquestador | 44 262 | 1527 |
| API: réplicas listas / reacción | 2 a 4 | 2 a 4 (el HPA pidió 6); 31 s, máximo a los 137 s, sin oscilar |

- El SLO de 400 ms todavía no se cumple en el pico. Causas medidas: (1) tras el vaciado de un nodo, 2 de
  las 3 réplicas del borde quedaron en k8s1, que llegó al 100 % de CPU (riesgo R-27); (2) 2 de las 6
  réplicas pedidas de la API no superaron su sonda de arranque (sin `FailedScheduling` ni rechazos de
  PostgreSQL; causa exacta sin determinar); (3) crédito, con una réplica fija, procesa unos 90 mensajes/s y
  acumuló 49 873 mensajes (riesgo R-26).
- Facturación, rastreo y notificaciones oscilaron (3 a 5 cambios de sentido): conviene revisar su
  `cooldownPeriod` y la ventana de estabilización.
- Mejoras: KEDA para crédito, reequilibrar el borde después de cada mantenimiento y escalar nodos.
