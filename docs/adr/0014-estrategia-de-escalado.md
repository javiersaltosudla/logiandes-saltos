# ADR-0014: Estrategia de escalado automático: HPA para la API y KEDA para los consumidores

Estado: Aceptado
Fecha: [completar: fecha del Paso 5, AAAA-MM-DD]

## Contexto
La demanda de LogiAndes no es constante: crece en noviembre y diciembre, varía a lo largo del día y tiene picos breves cuando un cliente corporativo carga cientos de pedidos de golpe. Hasta la Tarea 6 cada servicio tenía un número fijo de réplicas: sobredimensionar para el pico es caro y dimensionar para la media incumple el SLO de la API de pedidos (99,9 % de disponibilidad y p95 < 400 ms, Tarea 1) cuando llega el pico.

Los servicios no se comportan igual. La API de pedidos es **síncrona**: el cliente espera la respuesta y la carga se refleja en solicitudes por segundo y en CPU. Facturación, rastreo y notificaciones son **consumidores asíncronos** (Tarea 5): la carga se refleja en la longitud de su cola, no en solicitudes HTTP, y un mensaje puede esperar unos segundos sin incumplir su objetivo.

Restricciones del laboratorio: dos nodos k3s de 2 vCPU y 8 GiB (k8s1 y k8s2), sin Cluster Autoscaler; PostgreSQL con `max_connections = 100` para todos los servicios y Keycloak; Prometheus, Grafana y KEDA comparten los mismos nodos.

## Alternativas consideradas
1. **Réplicas fijas dimensionadas para el pico** - (+) Simple, sin arranques en frío. (-) Paga el pico todo el año y no responde a un pico mayor que el previsto.
2. **HPA solo por CPU en todos los servicios** - (+) Usa metrics-server, sin componentes nuevos. (-) La CPU es una señal tardía para la API y una mala señal para los consumidores: un consumidor que espera a un sistema externo tiene poca CPU y la cola crece igual. El HPA no puede bajar a cero.
3. **HPA (CPU del contenedor + solicitudes/s) para la API y KEDA (longitud de cola) para los consumidores** - (+) Cada servicio escala con la métrica que mejor refleja su carga; KEDA permite cero réplicas en los consumidores que lo toleran. (-) Más componentes (Prometheus, Prometheus Adapter, KEDA) y arranques en frío.
4. **VPA en modo automático** - (+) Ajusta requests sin intervención. (-) Reinicia pods para aplicar cambios y no puede combinarse con el HPA sobre la misma métrica de CPU. Se usa como referencia, no en automático: los requests se fijan con mediciones (Paso 1).

## Decisión
Adoptaremos la alternativa 3.

| Servicio | Mecanismo | Mín. / máx. | Métrica y objetivo | Justificación |
|---|---|---|---|---|
| pedidos-api | HPA `autoscaling/v2` | 2 / 6 | CPU del contenedor `servicio` (ContainerResource) 60 % y 30 solicitudes/s por pod (Prometheus Adapter sobre `istio_requests_total`) | Síncrona: N+1 (2) para tolerar la caída de una réplica o de un nodo. Máximo 6 por CPU libre y por conexiones a PostgreSQL |
| facturación | KEDA, cola `q.facturacion` | 0 / 6 | 20 mensajes por réplica | Asíncrona; el SLO mide facturas emitidas dentro de un plazo, en el que cabe un arranque en frío |
| notificaciones | KEDA, cola `q.notificaciones` | 0 / 4 | 50 mensajes por réplica | Asíncrona y sin plazo estricto |
| rastreo | KEDA, cola `q.rastreo` | 1 / 4 | 100 mensajes por réplica | No baja a cero: su SLO (99 % de posiciones visibles en menos de 30 s) no tolera un arranque en frío en cada ráfaga y recibe eventos de casi todos los pedidos |
| facturacion-consulta, orquestador, crédito, despacho, relevos | Réplicas fijas | 2 o 1 | - | Fuera del alcance de la tarea; quedan como siguiente cuello de botella a vigilar |
| PostgreSQL, RabbitMQ, Keycloak, borde | Sin autoescalado | - | - | Con estado o punto único de entrada (riesgo anotado) |

- **Velocidad de escalado (configuración de partida).** HPA: salida inmediata (hasta duplicar o +4 pods cada 15 s) y entrada con ventana de estabilización de 300 s y como máximo -50 % por minuto. KEDA: `pollingInterval` 10 s, `cooldownPeriod` 120 s y, entre 1 y N réplicas, ventana de 120 s para bajar. Si KEDA no puede leer una cola 3 veces seguidas, deja un número fijo de réplicas (`fallback`).
- **Requests y limits con datos.** Se miden con la carga media (50 pedidos/s, 10 min) y se calculan con `scaling/dimensionar.py`: request de CPU = p95 del consumo; request de memoria = p95 × 1,15; límite de memoria = 2 × request; límite de CPU de 1 núcleo en la aplicación (Python usa en la práctica un núcleo) y de 0,5 a 1 núcleo en el sidecar. Para pedidos-api, request de CPU = costo de CPU por solicitud × 30 / 0,60, de modo que las dos métricas del HPA apunten al mismo punto de trabajo.
- **Sondas.** Todas las cargas tienen `startupProbe`, `readinessProbe` y `livenessProbe`. La de vida nunca consulta PostgreSQL ni RabbitMQ.
- **Separación de la consulta de facturas** en el despliegue `facturacion-consulta` (síncrono, 2 réplicas fijas), para que el consumidor de facturación pueda bajar a cero sin cortar `GET /api/pedidos/<id>/factura`.
- **Presupuesto de conexiones a PostgreSQL.** Cada réplica de pedidos-api abre hasta `API_POOL` (6) + 1 conexiones; con todos los máximos a la vez se estiman 90 de las 97 disponibles (`scaling/capacidad.sh`).
- **Generador de carga.** Las pruebas pasan por el borde de la Tarea 6 (TLS, WAF y JWT). Solo la IP de app-1 queda exenta de la limitación de tasa por IP.

**Resultado de las pruebas (Pasos 4 y 5).**

| Perfil | Réplicas mín./máx. (pedidos-api) | Tiempo de reacción | p95 | Tasa de error | ¿Oscilación? | Ajuste |
|---|---|---|---|---|---|---|
| Rampa (hasta 150/s) | [completar] | [completar] | [completar] | [completar] | [completar] | - |
| Pico (50 → 250/s) | [completar] | [completar] | [completar] | [completar] | [completar] | - |
| Sostenida (100/s, 20 min) | [completar] | [completar] | [completar] | [completar] | [completar] | - |
| Pico (tras ajuste) | [completar] | [completar] | [completar] | [completar] | [completar] | [completar: A1, A2 o A3] |

Arranque en frío de facturación (de 0 réplicas a factura emitida): [completar] s antes del ajuste y [completar] s después.

**Ajuste adoptado (configuración final).** [completar: ajuste elegido en el Paso 5, qué se observó y qué cambió; por ejemplo «A1: objetivos de 20 solicitudes/s y 50 % de CPU, porque en el pico el p95 superó 400 ms durante N s mientras se creaban réplicas»]. La configuración vigente es la de `scaling/` con los ajustes activos en `scaling/kustomization.yaml`.

## Consecuencias
(+) La capacidad sigue a la demanda: a carga media corren 2 réplicas de la API y los consumidores de facturación y notificaciones pueden estar en cero.
(+) Las dos métricas del HPA se complementan: las solicitudes/s anticipan la subida y la CPU protege si cambia el costo de cada solicitud.
(+) Los requests reflejan consumos medidos: el planificador ubica los pods con datos reales y las alertas de capacidad tienen sentido.
(-) Un consumidor en cero tarda unos segundos en procesar el primer mensaje (arranque en frío medido en el Paso 5).
(-) El escalado de pods no agrega CPU: con dos nodos fijos, el máximo útil lo marca la capacidad del clúster. Por encima, los pods nuevos quedan en Pending y el SLO se degrada. En producción haría falta escalar nodos (Cluster Autoscaler o Karpenter sobre un grupo de autoescalado).
(-) PostgreSQL, el borde (una réplica fija en k8s1) y el orquestador de la SAGA (una réplica) no escalan: son los siguientes cuellos de botella.
(-) Dependencias nuevas que operar: Prometheus, Prometheus Adapter y KEDA. Si el adaptador cae, el HPA sigue con la CPU; si KEDA no puede leer RabbitMQ, aplica el `fallback`.

## Cumplimiento
- Manifiestos: `scaling/hpa-pedidos-api.yaml`, `scaling/keda/*.yaml`, `scaling/valores/prometheus-adapter.yaml`, `k8s/base/recursos/*.yaml`, `k8s/base/11-servicios.yaml` (sondas y sin `replicas` en los despliegues que escalan).
- Evidencias: `scaling/evidencias/dimensionamiento.csv`, `scaling/evidencias/arranque-en-frio-*.txt`, `load/resultados/*` (registro cada 15 s, resumen de k6 y eventos), tablero de Grafana «LogiAndes - Escalado» (`observability/grafana/`).
- Cada prueba se repite con `load/ejecutar.sh <perfil> <etiqueta>`.
