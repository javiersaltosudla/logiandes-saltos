# ADR-0006: Modo de replicación de la base transaccional

Estado: Aceptado
Fecha: 2026-12-03

> Nota de numeración: el enunciado de la Tarea 3 sugiere el nombre `0004-modo-de-replicacion.md`, pero el número 0004 ya está asignado a la mensajería asíncrona (Tarea 1). Para conservar la secuencia del registro, esta decisión se registra como ADR-0006.

## Contexto
La base transaccional (pedidos, clientes y comprobantes) tiene como objetivos RTO ≤ 15 min y RPO ≤ 1 min (Tarea 1, Tabla 3 y ADR-0002), y su justificación de negocio es que «un pedido confirmado no puede perderse». El SLI de la API de pedidos exige respuestas en menos de 400 ms. En la Tarea 3 se desplegó PostgreSQL 16 con Patroni en tres nodos (dos zonas de us-east-1) y se midieron, bajo carga y con la caída abrupta del primario, el RTO, el RPO y la latencia p95 de escritura en modo asíncrono y en modo síncrono por quórum (ANY 1).

| Medición (mediana de 3 repeticiones) | Asíncrono | Síncrono (ANY 1) |
|---|---|---|
| RTO ante la caída del primario | 27,54 s» | 25,89 s» |
| Escrituras confirmadas perdidas (RPO) | 0 | 0 |
| Latencia p95 de escritura | 2,65 ms» | 4,10 ms» |

## Alternativas consideradas
1. Replicación asíncrona para todo - (+) la menor latencia y las escrituras no dependen de las réplicas; (-) el RPO depende del retraso de la réplica en el instante de la caída: en las pruebas no se perdieron escrituras confirmadas (0 en 3 repeticiones), porque el retraso de las réplicas era de milisegundos; el modo no garantiza RPO 0 si la réplica está atrasada en el instante de la caída.
2. Síncrona con una réplica fija (`FIRST 1`, `synchronous_mode: on`) - (+) RPO 0; (-) si esa réplica falla o se atrasa, cada commit espera hasta que Patroni elige otra; la latencia depende de un solo nodo.
3. Síncrona por quórum (`ANY 1` entre las dos réplicas, `synchronous_mode: quorum`) - (+) RPO 0 con la réplica más rápida de las dos; tolera la caída de una réplica sin bloquear las escrituras; (-) agrega una ida y vuelta de red por commit (4,10 ms de p95 en las pruebas) y, si caen ambas réplicas, Patroni desactiva la espera (o bloquea las escrituras si se activa `synchronous_mode_strict`).
4. Combinación por tipo de transacción (`synchronous_commit` por sesión o transacción) - (+) las escrituras críticas esperan a la réplica y las de bajo valor no; (-) exige disciplina en el código y revisión de qué operaciones pueden perderse.

## Decisión
Adoptaremos la replicación síncrona por quórum (alternativa 3) como modo por defecto de la base transaccional, porque es la única que cumple de forma demostrada el requisito «un pedido confirmado no puede perderse» y su costo en latencia (4,10 ms de p95) es pequeño frente al presupuesto de 400 ms de la API. Para escrituras de bajo valor que toleran pérdida (por ejemplo, registros de auditoría técnica o estadísticas), el código podrá usar `SET LOCAL synchronous_commit = local` dentro de la transacción (alternativa 4). No se activará `synchronous_mode_strict`: si las dos réplicas fallan, se prefiere seguir aceptando pedidos con riesgo temporal de pérdida antes que detener el servicio, y esa condición genera una alerta.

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

## Verificación (Proyecto Final, 2026-12-20)
- `kill -9` de Patroni y PostgreSQL en el primario (pg2) con la carga media: pg1 asumió como líder en
  27,1 s (Tarea 3: 25,9 a 27,5 s) y los clientes volvieron a crear pedidos a los 28,8 s. Los 1656 pedidos
  confirmados durante el experimento estaban en el nuevo primario: **RPO 0**. Nunca hubo más de un nodo
  aceptando escrituras y pg2 volvió solo como `Quorum Standby` en `streaming`, sin retraso
  (`chaos/evidencias/primario-*`).
- Casi todo el tiempo de conmutación es la espera a que caduque la llave del líder muerto (`ttl: 30` en
  `data/patroni/patroni.yml.tftpl`). Bajarla a 20 s acortaría la interrupción, a cambio de más riesgo de
  conmutaciones innecesarias ante una pausa de red.
