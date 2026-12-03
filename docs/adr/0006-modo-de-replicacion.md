# ADR-0006: Modo de replicación de la base transaccional

Estado: Propuesto «cambiar a Aceptado al cerrar la Tarea 3»
Fecha: AAAA-MM-DD

> Nota de numeración: el enunciado de la Tarea 3 sugiere el nombre `0004-modo-de-replicacion.md`, pero el número 0004 ya está asignado a la mensajería asíncrona (Tarea 1). Para conservar la secuencia del registro, esta decisión se registra como ADR-0006.

## Contexto
La base transaccional (pedidos, clientes y comprobantes) tiene como objetivos RTO ≤ 15 min y RPO ≤ 1 min (Tarea 1, Tabla 3 y ADR-0002), y su justificación de negocio es que «un pedido confirmado no puede perderse». El SLI de la API de pedidos exige respuestas en menos de 400 ms. En la Tarea 3 se desplegó PostgreSQL 16 con Patroni en tres nodos (dos zonas de us-east-1) y se midieron, bajo carga y con la caída abrupta del primario, el RTO, el RPO y la latencia p95 de escritura en modo asíncrono y en modo síncrono por quórum (ANY 1).

| Medición (mediana de «[completar: n]» repeticiones) | Asíncrono | Síncrono (ANY 1) |
|---|---|---|
| RTO ante la caída del primario | «[completar] s» | «[completar] s» |
| Escrituras confirmadas perdidas (RPO) | «[completar]» | «[completar]» |
| Latencia p95 de escritura | «[completar] ms» | «[completar] ms» |

## Alternativas consideradas
1. Replicación asíncrona para todo - (+) la menor latencia y las escrituras no dependen de las réplicas; (-) el RPO depende del retraso de la réplica en el instante de la caída: en las pruebas se perdieron «[completar]» escrituras confirmadas.
2. Síncrona con una réplica fija (`FIRST 1`, `synchronous_mode: on`) - (+) RPO 0; (-) si esa réplica falla o se atrasa, cada commit espera hasta que Patroni elige otra; la latencia depende de un solo nodo.
3. Síncrona por quórum (`ANY 1` entre las dos réplicas, `synchronous_mode: quorum`) - (+) RPO 0 con la réplica más rápida de las dos; tolera la caída de una réplica sin bloquear las escrituras; (-) agrega una ida y vuelta de red por commit («[completar] ms» de p95 en las pruebas) y, si caen ambas réplicas, Patroni desactiva la espera (o bloquea las escrituras si se activa `synchronous_mode_strict`).
4. Combinación por tipo de transacción (`synchronous_commit` por sesión o transacción) - (+) las escrituras críticas esperan a la réplica y las de bajo valor no; (-) exige disciplina en el código y revisión de qué operaciones pueden perderse.

## Decisión
«[completar después de medir; texto sugerido si los resultados confirman la tendencia esperada]» Adoptaremos la replicación síncrona por quórum (alternativa 3) como modo por defecto de la base transaccional, porque es la única que cumple de forma demostrada el requisito «un pedido confirmado no puede perderse» y su costo en latencia («[completar] ms» de p95) es pequeño frente al presupuesto de 400 ms de la API. Para escrituras de bajo valor que toleran pérdida (por ejemplo, registros de auditoría técnica o estadísticas), el código podrá usar `SET LOCAL synchronous_commit = local` dentro de la transacción (alternativa 4). No se activará `synchronous_mode_strict`: si las dos réplicas fallan, se prefiere seguir aceptando pedidos con riesgo temporal de pérdida antes que detener el servicio, y esa condición genera una alerta.

## Consecuencias
(+) RPO 0 ante la caída del primario mientras al menos una réplica esté sana.
(+) La caída de una réplica no detiene las escrituras.
(-) Cada commit espera una ida y vuelta de red entre zonas.
(-) Si ambas réplicas fallan, el sistema vuelve temporalmente al comportamiento asíncrono.
(-) La replicación no protege contra errores lógicos (un DELETE se replica): sigue siendo necesario el respaldo continuo con PITR.

## Cumplimiento
- `SHOW synchronous_standby_names` en el primario devuelve `ANY 1 (...)` y `pg_stat_replication.sync_state` muestra `quorum`.
- La prueba de caída del primario (scripts en `data/scripts/`) se repite en el Proyecto Final y debe dar cero escrituras confirmadas perdidas.
- Alerta si el número de réplicas sincronizables es menor que 1 o si el retraso de replicación supera 60 s.

## Relación con requisitos y riesgos
- Tarea 1: RTO ≤ 15 min y RPO ≤ 1 min de la base transaccional; riesgos R-01 (base en instancia única) y R-02 (respaldo nocturno sin restauración probada).
- ADR-0002: la replicación entre zonas complementa la réplica entre regiones del warm standby (pendiente para el Proyecto Final).
