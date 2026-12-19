
## Actualización Tarea 7 (2026-12-18)
Escalado automático: HPA para la API de pedidos (CPU del contenedor y solicitudes/s), KEDA para facturación, rastreo y notificaciones (longitud de cola, con escalado a cero en facturación y notificaciones), requests y limits medidos y pruebas de carga con k6 a través del borde de la Tarea 6 (detalle en `scaling/`, `load/resultados/` y ADR-0014). Pilar de eficiencia del rendimiento.

| Riesgo | Pregunta | Estado tras la Tarea 7 | Evidencia |
|---|---|---|---|
| R-14 Capacidad fija, sin escalado ni pruebas de carga | PERF 2 | Mitigado en dev: requests calculados con el consumo medido a carga media (50 pedidos/s); la API escala de 2 a 4 réplicas en 15 a 45 s y los consumidores hasta 6 (facturación), 4 (rastreo) y 4 (notificaciones). Límite: dos nodos fijos y un borde de una réplica | ADR-0014, `scaling/evidencias/dimensionamiento.csv` |
| R-14 | PERF 5 | Mitigado en dev: KPI definidos (p95, tasa de error, réplicas, colas, CPU), tablero de Grafana como código y pruebas de rampa, pico y sostenida repetibles. Resultado: con 100 pedidos/s o más el p95 de extremo a extremo (796 a 2201 ms) supera el SLO de 400 ms, aunque en la API se mantiene entre 121 y 199 ms. Pendiente: alertas por consumo del presupuesto de error (Proyecto Final) | `observability/grafana/logiandes-escalado.json`, `load/resultados/` |
| R-14 | PERF 1 | Reforzado: decisiones de escalado basadas en mediciones y un ajuste verificado (A4: oscilación de rastreo de 7 a 3 cambios) | Tabla de resultados del ADR-0014 |
| R-14 | REL 7 | Reforzado: la capacidad se adapta a la demanda; N+1 en la API con réplicas en k8s1 y k8s2. Pendiente: escalar nodos y el borde | `scaling/hpa-pedidos-api.yaml`, prueba Pico |
| R-15 Datos sin métricas de rendimiento | PERF 3 | Medido: 50 de 100 conexiones a PostgreSQL con 100 pedidos/s sostenidos; la base no es el límite actual | `load/resultados/sostenida-conexiones.txt` |
| R-21 Borde de una réplica fija en un nodo (nuevo) | PERF 2, REL 10 | Abierto: el WAF consume 1,1 a 1,2 núcleos con unos 120 pedidos/s y satura k8s1; además es un punto único de falla | `load/resultados/rampa-diagnostico.txt` |
| R-22 Orquestador de la SAGA con una réplica (nuevo) | PERF 2, REL 7 | Abierto: procesa unos 59 eventos/s; con carga alta las confirmaciones y facturas se atrasan hasta 12,5 min | Resúmenes de rampa y sostenida |

Resultado de las pruebas: la API escaló sin oscilar y sin errores 5xx en todos los perfiles; el SLO de p95 se incumplió desde 100 pedidos/s por el borde y el orquestador, que no escalan. El ajuste A4 estabilizó rastreo sin afectar su SLO.

Hito en AWS Well-Architected Tool: «T7 - Escalado automático».
