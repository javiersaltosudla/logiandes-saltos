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
| R-22 Borde de una réplica fija en un nodo (nuevo) | PERF 2, REL 10 | Abierto: el WAF consume 1,1 a 1,2 núcleos con unos 120 pedidos/s y satura k8s1; además es un punto único de falla | `load/resultados/rampa-diagnostico.txt` |
| R-23 Orquestador de la SAGA con una réplica (nuevo) | PERF 2, REL 7 | Abierto: procesa unos 59 eventos/s; con carga alta las confirmaciones y facturas se atrasan hasta 12,5 min | Resúmenes de rampa y sostenida |

Resultado de las pruebas: la API escaló sin oscilar y sin errores 5xx en todos los perfiles; el SLO de p95 se incumplió desde 100 pedidos/s por el borde y el orquestador, que no escalan. El ajuste A4 estabilizó rastreo sin afectar su SLO.

Hito en AWS Well-Architected Tool: «T7 - Escalado automático».

*Corrección de numeración (Proyecto Final):* R-21 ya existía desde la Tarea 1 («Red no configurada para
rendimiento», PERF 4). Los dos riesgos nuevos de la Tarea 7 pasan a ser **R-22** (borde) y **R-23**
(orquestador).

## Actualización Proyecto Final (2026-12-20)
Revisión completa de las 57 preguntas sobre el entorno del Proyecto Final: alta disponibilidad en 2 zonas,
borde replicado, observabilidad por SLO, experimentos de resiliencia, rampa a 3× y costo por capacidad. Se
mantuvo el criterio de la línea base: una práctica se marca solo si está implementada y verificada con
evidencia del repositorio.

- **Hito guardado:** «PF - Final».
- **Informe PDF de la herramienta:** `docs/img/LogiAndes-PF_wellarchitected.pdf`

| Pilar | Alto T1 | Alto PF | Medio T1 | Medio PF | Sin riesgo PF |
|---|---|---|---|---|---|
| Excelencia operativa | 9 | 7 | 1 | 1 | 3 |
| Seguridad | 11 | 6 | 0 | 2 | 3 |
| Fiabilidad | 13 | 5 | 0 | 3 | 5 |
| Eficiencia del rendimiento | 4 | 2 | 1 | 3 | 0 |
| Optimización de costos | 10 | 3 | 1 | 4 | 4 |
| Sostenibilidad | 0 | 0 | 0 | 0 | 1 (5 no aplica) |
| **Total** | **47** | **23** | **3** | **13** | **16** |

Los riesgos altos bajaron de 47 a 23 y las preguntas sin riesgo subieron de 2 a 16. Los riesgos medios
subieron de 3 a 13 porque varias preguntas pasaron de alto a medio: ya tienen aplicada la mayoría de sus
prácticas, pero no todas.

Siguen en riesgo alto, sin cambios desde la Tarea 1, OPS 2 y OPS 3 (organización y cultura de un equipo; el
laboratorio tiene un solo responsable, se acepta), SEC 10 (respuesta a incidentes, ligada a R-19) y REL 1
(Service Quotas, no tratada en las tareas, se registra con R-14). Los demás riesgos altos corresponden a
preguntas cuyas prácticas el laboratorio cubre solo en parte; el detalle está en las notas de cada pregunta
del informe PDF.

*Cobertura:* se verificó que cada pregunta con riesgo en la línea base tenga un hallazgo en la matriz. Se
completó la columna de preguntas: REL 8 y COST 11 se tratan con R-12, REL 6 con R-13, y PERF 1, PERF 5 y
COST 9 con R-14. COST 5 y COST 10 (incluidas en R-16) se cubren con el inventario de costos del Proyecto
Final y con la revisión por hitos de cada tarea.

## Matriz final (Proyecto Final, 2026-12-20)
Estado de cada riesgo alto o medio de la línea base y de los riesgos nuevos. **Mitigado**: implementado y
verificado con evidencia. **Aceptado**: se decide convivir con él, con justificación. **Pendiente**: falta
trabajo para cerrarlo. R-17 se retiró en la Tarea 1.

| Riesgo | Pilar (pregunta) | Estado final | Cómo se trató / justificación | Evidencia |
|---|---|---|---|---|
| R-01 Base transaccional en instancia única | REL 11 | Mitigado | Patroni con 3 nodos en 2 zonas y replicación síncrona por quórum; experimento 2 del PF (kill -9 del primario bajo carga) | ADR-0006, `chaos/evidencias/primario-*` |
| R-02 Respaldo nunca restaurado | REL 9 y 12 | Mitigado | WAL continuo y cifrado en S3 (repo1) y en Silo (repo2); PITR (T3) y restauración desde repo2 con huellas idénticas (PF) | `data/evidencias/restauracion-pf-*` |
| R-03 Sin plan de DR ni pruebas | REL 12 y 13 | Pendiente (parcial) | Runbooks, experimentos y reconstrucción total medida con `make up` en la región primaria; la región de recuperación us-east-2 no se despliega | `infra/evidencias/despliegue-*`, `docs/runbooks/` |
| R-04 Cómputo y balanceador en una zona | REL 2 y 10 | Mitigado | 3 nodos k8s en 2 zonas, NLB del borde en 2 zonas, datos y mensajería en 2 zonas; experimento 1 (drain de k8s2) | ADR-0016, `chaos/evidencias/nodo-*` |
| R-05 Ingesta directa a la base, cargas sin segmentar | REL 3 y 4 | Mitigado | Servicios separados y colas por dominio con DLQ; rastreo consume su cola | ADR-0001, ADR-0010 |
| R-06 Falla gris sin timeouts ni circuit breakers | REL 5 | Mitigado | Timeout de 1 s en la malla y 3 s en el cliente, sin reintentos sobre un servicio lento, outlierDetection, sondas de preparación; experimento 4 | `chaos/latencia/`, `chaos/evidencias/latencia-*` |
| R-07 Facturación síncrona con el SRI | REL 4 | Mitigado | Facturación asíncrona e idempotente; experimento 3 (consumidor detenido): facturas = pedidos confirmados, 0 duplicados | `chaos/evidencias/consumidor-*` |
| R-08 VPN única al WMS | REL 2 | Pendiente | El WMS on-premise no forma parte del laboratorio; el diseño de dos túneles (ADR-0003) queda por implementar | ADR-0003 |
| R-09 Credenciales compartidas, sin MFA | SEC 1, 2 y 3 | Mitigado (MFA pendiente) | Identidades nominales (Keycloak), una cuenta por servicio en PostgreSQL, RabbitMQ y Silo, SPIFFE en la malla, secretos fuera de Git y por stdin | ADR-0012, `make preflight` |
| R-10 Datos personales y cifrado | SEC 1, 7, 8 y 9 | Mitigado | Clasificación (ADR-0007), SSE-KMS por dominio, TLS y mTLS en tránsito | ADR-0007, ADR-0011 |
| R-11 Red y cómputo sin protección | SEC 5, 6 y 11 | Mitigado (escaneo de imágenes pendiente) | Nodos privados, bastión, WAF en bloqueo, limitación de tasa, pods sin root | ADR-0013, panel WAF 403/429 |
| R-12 Operación manual | OPS 2, 3, 5, 6 y 7; REL 8; COST 11 | Mitigado (pipeline pendiente) | Todo el entorno con un comando (`make up/test/down`) desde un solo repositorio; tiempo medido | `Makefile`, `infra/scripts/` |
| R-13 Sin observabilidad basada en SLO | OPS 4, 8, 9, 10 y 11; REL 6 | Mitigado | Tablero como código con SLI, presupuesto restante, colas, réplicas, WAF y 429; alertas por consumo del presupuesto con runbook; Loki y Tempo con trace_id | ADR-0015, `observability/`, `chaos/evidencias/alerta-*` |
| R-14 Capacidad no validada a 3× | REL 1 y 7; PERF 1, 2 y 5; COST 9 | Pendiente (mejora parcial) | Rampa de 10 a 150 pedidos/s: 101 999 pedidos, 0 % de error (Tarea 7: 10,2 %) y p95 de extremo a extremo de 663 ms (Tarea 7: 2201 ms), aún sobre el SLO de 400 ms. Causas medidas: borde concentrado en k8s1 tras el vaciado (R-27), crédito con una réplica fija (R-26) y réplicas nuevas de la API que no pasaron la sonda de arranque bajo carga. Sin escalado de nodos. REL 1 (Service Quotas) no se trató | `load/resultados/rampa-pf-*` |
| R-15 Seguimiento sin caché | PERF 3 | Aceptado | La base no es el límite: p95 de las consultas principales y conexiones medidas dentro del presupuesto; una caché agregaría un componente sin beneficio medible | `data/scripts/latencia-consultas.sh`, panel de la capa de datos |
| R-16 Sin gestión financiera | COST 1 a 7 y 10 | Mitigado | Costo por hora, por mes y por cada 1000 pedidos con precios con fuente; recomendaciones cuantificadas; etiquetas y presupuesto (T2) | `finops/` |
| R-18 Base de rastreo en una zona | REL 11 | Mitigado | `svc_rastreo` vive en el clúster Patroni de 3 nodos en 2 zonas | ADR-0006 |
| R-19 Sin detección de eventos de seguridad | SEC 4 y 10 | Pendiente (parcial) | Registros del WAF y de los servicios centralizados en Loki y panel de 403/429; faltan CloudTrail/GuardDuty y alertas de seguridad | Panel «Borde» del tablero |
| R-20 Costo de la replicación entre regiones | COST 8 | Aceptado | Estimado en la T3 (≈ US$6,4/mes); sin segunda región en el laboratorio no hay costo que medir | Informe T3 |
| R-21 Red no configurada para rendimiento (CDN) | PERF 4 | Aceptado | La API es B2B, sin contenido estático; el borde es interno. Una CDN no reduce la latencia medida, que se concentra en el WAF y la SAGA | ADR-0016 |
| R-22 Borde de una réplica en un nodo | PERF 2, REL 10 | Mitigado | 3 réplicas repartidas por nodo detrás de un NLB interno, PDB | ADR-0016, experimento 1 |
| R-23 Orquestador de la SAGA con una réplica | PERF 2, REL 7 | Mitigado | KEDA por la cola `q.saga-pedidos` (2 a 4 réplicas), seguro por bloqueo de fila e idempotencia | `scaling/keda/orquestador.yaml` |
| R-24 Plano de control de k3s y Keycloak en un solo nodo (k8s1) (nuevo) | REL 10 | Aceptado | Si cae k8s1 los pods ya en marcha siguen atendiendo, pero no hay reprogramación ni nuevos tokens. En producción: k3s con 3 servidores y Keycloak en HA | ADR-0016 |
| R-25 Observabilidad concentrada en k8s3 (nuevo) | OPS 8 | Aceptado | Si cae k8s3 se pierde visibilidad, no servicio. En producción: almacenamiento de objetos para Loki/Tempo y Prometheus replicado | ADR-0015 |
| R-26 Crédito con una réplica fija (nuevo) | PERF 2 | Pendiente | En la rampa su cola llegó a 49 873 mensajes: la confirmación se atrasa aunque el cliente no recibe errores. Mejora: escalarlo con KEDA por su cola, como los demás consumidores | `load/resultados/rampa-pf-*` |
| R-27 Borde desequilibrado tras un mantenimiento (nuevo) | PERF 2, REL 10 | Pendiente | Tras el vaciado de k8s2, 2 de las 3 réplicas del borde quedaron en k8s1, que llegó al 100 % de CPU en la rampa. Mejora: reinicio escalonado del borde tras cada mantenimiento o un descheduler | `chaos/evidencias/nodo-*`, `load/resultados/rampa-pf-*` |
| R-28 SLI de latencia sin TLS ni WAF (nuevo) | OPS 8 | Pendiente | En el pico el tablero marcó ~95 ms (gateway hacia la API) y el cliente vivió 663 ms. Mejora: medir también en el NLB o con una sonda externa | Tablero de escalado, resumen de la rampa |

De los 20 hallazgos de la línea base, 13 quedan mitigados, 3 se aceptan con justificación y 4 siguen
pendientes: la región de recuperación (R-03), la VPN al WMS (R-08) y la detección de eventos de seguridad
(R-19), que dependen de componentes que el laboratorio no incluye, y la latencia en el pico (R-14), que mejoró
mucho pero no alcanzó el SLO. De los riesgos nuevos, los dos de la Tarea 7 (R-22 y R-23) quedaron mitigados,
dos se aceptan (R-24 y R-25) y tres, encontrados al medir (R-26 a R-28), quedan pendientes con su mejora
definida.
