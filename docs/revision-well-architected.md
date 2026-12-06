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

## Actualización Tarea 4 («[completar: fecha]»)
| Riesgo | Pregunta | Estado tras la Tarea 4 | Evidencia |
|---|---|---|---|
| R-10 Datos personales sin clasificar, cifrado no verificado y transferencia internacional sin evaluar | SEC 7, 8 y 9 | Mitigado en dev: inventario y clasificación (ADR-0007), cifrado SSE-KMS por dominio verificado objeto a objeto, TLS en tránsito; la transferencia internacional queda evaluada y con decisión documentada | ADR-0007, `storage/evidencias/` |
| R-09 Credenciales compartidas | SEC 2 y 3 | Mitigado en el almacenamiento: una cuenta por servicio con política de mínimo privilegio y pruebas de acceso denegado | `storage/politicas/`, matriz de accesos |
| R-02 Respaldo nunca restaurado | REL 9 | Reforzado: segunda copia (repo2) con verificación (`pgbackrest verify`) y restauración de prueba | Informe de la Tarea 4 |

Hito sugerido en AWS Well-Architected Tool: «T4 - Almacenamiento de objetos».
