
## Actualización Tarea 7 ([completar: fecha del Paso 5])
Escalado automático: HPA para la API de pedidos (CPU del contenedor y solicitudes/s), KEDA para facturación, rastreo y notificaciones (longitud de cola, con escalado a cero en facturación y notificaciones), requests y limits medidos y pruebas de carga con k6 (detalle en `scaling/`, `load/resultados/`, ADR-0014 y en el informe de la Tarea 7). Pilar de eficiencia del rendimiento.

| Riesgo | Pregunta | Estado tras la Tarea 7 | Evidencia |
|---|---|---|---|
| R-14 Capacidad fija, sin escalado ni pruebas de carga | PERF 2 | Mitigado en dev: requests y limits calculados con el consumo medido (p95 con carga media); la API escala de 2 a 6 réplicas y los consumidores de 0 o 1 a 4 o 6 según su cola. Límite: dos nodos fijos, sin escalado de nodos | ADR-0014, `scaling/evidencias/dimensionamiento.csv` |
| R-14 | PERF 5 | Mitigado en dev: KPI definidos (p95, tasa de error, réplicas, longitud de colas, CPU por pod), tablero de Grafana como código y pruebas de rampa, pico y sostenida repetibles con k6. Pendiente: alertas por tasa de consumo del presupuesto de error (Proyecto Final) | `observability/grafana/logiandes-escalado.json`, `load/resultados/` |
| R-14 | PERF 1 | Reforzado: decisión de escalado basada en pruebas comparativas (antes y después del ajuste del Paso 5) y no en suposiciones | Tabla de resultados del ADR-0014 |
| R-14 | REL 7 | Reforzado: la capacidad se adapta a la demanda; N+1 en la API (mínimo 2 réplicas repartidas entre k8s1 y k8s2). Pendiente: escalar nodos (Cluster Autoscaler o Karpenter) | `scaling/hpa-pedidos-api.yaml`, prueba Pico |
| R-15 Datos sin métricas de rendimiento | PERF 3 | Parcial: se mide el presupuesto de conexiones a PostgreSQL con el máximo de réplicas (`max_connections` 100). PostgreSQL no escala y es el siguiente cuello de botella con carga alta | `scaling/capacidad.sh --db` |

Resultado de las pruebas: [completar con la Tabla 1 del informe o un resumen de una línea por perfil].

Hito sugerido en AWS Well-Architected Tool: «T7 - Escalado automático».
