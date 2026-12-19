# Revisión Well-Architected - LogiAndes (línea base, Tarea 1)

- **Herramienta:** AWS Well-Architected Tool, lente "AWS Well-Architected Framework" (versión del 25 de febrero de 2025).
- **Carga de trabajo:** LogiAndes-T1 (us-east-1, us-east-2), entorno de preproducción.
- **Fecha de la revisión:** 2026-11-27.
- **Hito guardado:** "T1 - Linea base".
- **Preguntas respondidas:** 57/57.
- **Criterio:** una práctica se marcó como aplicada solo si está implementada y verificada, o si es una práctica de definición que ha sido documentada la Tarea 1 (SLI/SLO, RTO/RPO, prioridades, selección de región). Aquello que ha sido diseñado pero que no se ha implementado se considera como riesgo en las notas de cada pregunta.
- **Informe PDF de la herramienta:** `docs/img/LogiAndes-T1_wellarchitected.pdf`

## Resumen
| Pilar | Riesgo alto | Riesgo medio | Sin riesgo | No aplica |
|---|---|---|---|---|
| Excelencia operativa | 9 | 1 | 1 | 0 |
| Seguridad | 11 | 0 | 0 | 0 |
| Fiabilidad | 13 | 0 | 0 | 0 |
| Eficiencia del rendimiento | 4 | 1 | 0 | 0 |
| Optimización de costos | 10 | 1 | 0 | 0 |
| Sostenibilidad | 0 | 0 | 1 | 5 |
| **Total** | **47** | **3** | **2** | **5** |

- **Riesgos medios:** OPS 9 (comprensión del estado de las operaciones), PERF 1 (selección de patrones y recursos), COST 11 (costo del esfuerzo).
- **Sin riesgo:** OPS 1 (prioridades definidas en la Tarea 1) y SUS 1 (región elegida en ADR-0003).

## Registro de riesgos
Ver la sección 5 del documento de arquitectura (R-01 a R-20). Cada hallazgo indica la pregunta de la herramienta en la que se registró.

## Actualización Tarea 3 (2026-12-03)
Mediciones de la capa de datos (detalle en `data/evidencias/` y en el informe de la Tarea 3).

| Riesgo | Pregunta | Estado tras la Tarea 3 | Evidencia |
|---|---|---|---|
| R-01 Base transaccional en instancia única | REL 11 | Mitigado en dev: primario y dos réplicas en dos zonas con Patroni; conmutación automática medida en 25,9–27,5 s (medianas síncrono/asíncrono) | `data/evidencias/resultados.csv` |
| R-02 Respaldo nocturno nunca restaurado | REL 9 y 12 | Mitigado en dev: WAL archivado de forma continua y cifrado; PITR probada en 28,7 s | `data/evidencias/pitr.log` |
| R-03 Sin plan de DR ni pruebas | REL 12 y 13 | Parcial: procedimientos de conmutación y PITR documentados y probados en la región primaria; la réplica en us-east-2 queda para el Proyecto Final | ADR-0006 |
| R-20 Costo de la replicación entre regiones no estimado | COST 8 | Parcial: volumen de WAL medido de ≤ 911 MB/h (avance de LSN; cota superior que incluye el relleno de archive_timeout), unos US$6,4 al mes a US$0,01/GB entre us-east-1 y us-east-2 | Informe, sección 7 |

Hito sugerido en AWS Well-Architected Tool: «T3 - Capa de datos».

## Actualización Tarea 4 (2026-12-07)
| Riesgo | Pregunta | Estado tras la Tarea 4 | Evidencia |
|---|---|---|---|
| R-10 Datos personales sin clasificar, cifrado no verificado y transferencia internacional sin evaluar | SEC 7, 8 y 9 | Mitigado en dev: inventario y clasificación (ADR-0007), cifrado SSE-KMS por dominio verificado objeto a objeto, TLS en tránsito; la transferencia internacional queda evaluada y con decisión documentada | ADR-0007, `storage/evidencias/` |
| R-09 Credenciales compartidas | SEC 2 y 3 | Mitigado en el almacenamiento: una cuenta por servicio con política de mínimo privilegio y pruebas de acceso denegado | `storage/politicas/`, matriz de accesos |
| R-02 Respaldo nunca restaurado | REL 9 | Reforzado: segunda copia (repo2) con verificación (`pgbackrest verify`) y restauración de prueba | Informe de la Tarea 4 |

Hito sugerido en AWS Well-Architected Tool: «T4 - Almacenamiento de objetos».

## Actualización Tarea 5 (2026-12-14)
Integración asíncrona con RabbitMQ y SAGA del pedido (detalle en `services/evidencias/` y en el informe de la Tarea 5).

| Riesgo | Pregunta | Estado tras la Tarea 5 | Evidencia |
|---|---|---|---|
| R-07 Facturación síncrona con el SRI | REL 4 | Mitigado en dev: facturación consume `PedidoConfirmado` de forma asíncrona e idempotente, con reintentos de 5 s, 30 s y 2 min y DLQ vigilada; el pedido se confirma aunque el sistema externo falle | ADR-0009, ADR-0010, `services/evidencias/verificacion.txt` |
| R-06 Falla gris de la API sin aislamiento | REL 5 | Parcial: los servicios ya no se llaman de forma síncrona entre sí; un consumidor detenido solo acumula mensajes en su cola (prueba del Paso 5). Quedan pendientes timeouts y circuit breakers en las llamadas externas | `services/evidencias/fallas-tiempos.txt` |
| R-09 Credenciales compartidas | SEC 2 y 3 | Reforzado: un usuario de RabbitMQ y un rol de PostgreSQL por servicio, con permisos de tópico por dominio y pruebas de acceso denegado | `messaging/scripts/configurar-cluster.sh`, matriz de permisos |
| R-12 Operación manual | OPS 5 y 6 | Reforzado: nodos con OpenTofu y topología, usuarios y políticas como código | `infra/modules/messaging/`, `messaging/definiciones/` |
| R-13 Sin alertas ni observabilidad | OPS 8 | Parcial: métricas de RabbitMQ en Prometheus y alertas `MensajesEnDLQ`, `ColaDeNegocioAcumulada` y `NodoRabbitMQCaido` | `messaging/prometheus/alertas.yml` |
| R-04 Cómputo y red sin redundancia | REL 10 | Reforzado para la mensajería: tres nodos con colas de quórum; la caída de un nodo bajo carga no perdió mensajes (mq2 detenido 47 s bajo carga: 14 998 pedidos aceptados, 0 mensajes perdidos y 0 facturas duplicadas). Limitación: dos de los tres nodos comparten zona | Paso 5 del informe |

Hito sugerido en AWS Well-Architected Tool: «T5 - Integración asíncrona».

## Actualización Tarea 6 (2026-12-13)
Borde seguro y comunicación Zero Trust: k3s con Istio (mTLS estricto y autorización por identidad), Keycloak (OIDC) y Nginx con ModSecurity y OWASP CRS (detalle en `k8s/evidencias/`, en `docs/seguridad/modelo-amenazas.md` y en el informe de la Tarea 6). Pilar de seguridad.

| Riesgo | Pregunta | Estado tras la Tarea 6 | Evidencia |
|---|---|---|---|
| R-11 Red y cómputo sin protección | SEC 5 y 6 | Mitigado en dev: un único borde con WAF en bloqueo (CRS 4.25, PL1) y limitación de tasa por IP; nodo k3s privado (API y borde solo desde el bastión); NetworkPolicy en Keycloak; pods sin root, sin escalada de privilegios y sin token de la API de Kubernetes. Pendiente: escaneo de imágenes (Trivy) | ADR-0013, pruebas P1 a P3 y P9 |
| R-09 Credenciales compartidas, sin MFA ni identidades nominales | SEC 2 y 3 | Reforzado: identidades nominales en Keycloak (usuarios y clientes por integración), roles cliente-corporativo, despachador y auditor, tokens de 2 a 5 minutos, identidad SPIFFE por servicio. Pendiente: MFA para usuarios | `k8s/evidencias/03-keycloak-realm.txt`, pruebas P4 y P5 |
| R-10 Cifrado en tránsito | SEC 9 | Reforzado: mTLS estricto entre todos los pods de LogiAndes con certificados de corta vida; TLS 1.2/1.3 en el borde. El tráfico a PostgreSQL y RabbitMQ conserva su TLS propio | `k8s/evidencias/02-malla.txt`, prueba P6 |
| R-19 Sin detección de eventos de seguridad | SEC 4 y 10 | Parcial: registro de auditoría de ModSecurity con el ID de regla, registro de acceso de los proxies con la decisión de autorización y autor de cada pedido. Pendiente: retención central y alertas (tablero del Proyecto Final) | `k8s/evidencias/04-*.txt` |

Hito sugerido en AWS Well-Architected Tool: «T6 - Borde seguro y Zero Trust».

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
