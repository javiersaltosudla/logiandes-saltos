# ADR-0009: Coordinación de la SAGA del pedido mediante orquestación

Estado: Aceptado
Fecha: 2026-12-12

> El enunciado de la Tarea 5 nombra este registro `0006-coordinacion-saga.md`; en este repositorio el número 0006 ya corresponde al modo de replicación (Tarea 3), por lo que se usa el siguiente número libre.

## Contexto
El flujo de pedido abarca tres servicios con bases propias (pedidos, crédito y despacho) y no existe una transacción global entre ellas: el commit en dos fases bloquea recursos y no está disponible entre PostgreSQL y RabbitMQ. Se necesita una SAGA de cuatro pasos (T1 crear pedido, T2 reservar cupo, T3 asignar vehículo, T4 confirmar) con compensaciones en orden inverso (C2 liberar cupo, C1 cancelar pedido) cuando un paso de negocio falla, por ejemplo «no hay vehículo con cobertura».

Las características priorizadas en la Tarea 1 que pesan en la decisión son la recuperabilidad (prioridad 3), la fiabilidad de las escrituras (4) y la auditabilidad que exige el SRI, además de la necesidad del negocio de conocer en todo momento el estado de un pedido.

Según Ford et al. (2021, cap. 12), la saga queda definida por tres dimensiones: comunicación, consistencia y coordinación. La comunicación es asíncrona (RabbitMQ) y la consistencia es eventual (cada servicio confirma su transacción local), así que la decisión se reduce a la coordinación.

## Alternativas consideradas
1. **Coreografía — Anthology Saga (asíncrona, eventual, coreografiada).** (+) Es el patrón menos acoplado y el de mayor escalabilidad. Añadir un servicio interesado solo requiere suscribirlo. (-) El estado del pedido queda repartido entre servicios y hay que reconstruirlo con trazas. Cada participante debe conocer qué fallos ajenos lo obligan a compensar. La complejidad crece con cada camino de error.
2. **Orquestación — Parallel Saga (asíncrona, eventual, orquestada).** (+) Un único lugar conoce el flujo, el estado y los errores. La compensación se ordena reutilizando los mismos canales del camino feliz. El estado se consulta en una tabla. (-) Los participantes dependen del orquestador, que concentra la lógica del flujo y es un punto de coordinación que hay que escalar.
3. **Epic Saga (síncrona, atómica, orquestada).** (+) Imita el comportamiento de un monolito. (-) Es la más acoplada y la de peor capacidad de respuesta. Además, ata el pedido a la disponibilidad de todos los participantes, que es justo el problema de la Tarea 1.

## Decisión
Se adopta la **orquestación** (alternativa 2), que en la taxonomía de Ford et al. corresponde a una **Parallel Saga** (comunicación asíncrona, consistencia eventual y coordinación orquestada).

- El orquestador vive en el servicio de pedidos (dueño del agregado *pedido*), no en un componente global.
- La máquina de estados se persiste en `saga_pedido`, y el historial de cada transición en `saga_transiciones`.
- Cada transición, junto con el comando siguiente, se escribe en la **misma transacción** que el cambio de estado, a través del outbox. Así no hay escritura dual.
- Estados: `PENDIENTE → CUPO_RESERVADO → CONFIRMADO`; `PENDIENTE → CANCELADO` (cupo rechazado, nada que compensar); `CUPO_RESERVADO → COMPENSANDO → CANCELADO` (vehículo no disponible: C2 y luego C1).
- T4 (confirmar) es el paso pivote.
- C3 (liberar vehículo) no se necesita: el fallo de T3 ocurre dentro de la transacción local de despacho, que no deja ningún vehículo reservado.
- Las compensaciones son idempotentes: liberar un cupo ya liberado no cambia el saldo.

## Consecuencias
| Dimensión (Ford et al., 2021) | Efecto de la decisión |
|---|---|
| Acoplamiento | Más alto que en coreografía: crédito y despacho solo reciben comandos del orquestador. Se mitiga con contratos versionados (catálogo v1) y con permisos de tópico que impiden que un participante publique comandos. |
| Manejo de errores | Centralizado: cada respuesta de fallo tiene una sola transición posible y la compensación se ordena desde un único lugar. Las respuestas tardías o fuera de orden se registran como `ignorado` y nunca hacen retroceder la SAGA. |
| Recuperabilidad y estado | El estado de cada pedido se consulta con una sola consulta (`GET /pedidos/{id}` o la tabla `saga_pedido`). Una caída del orquestador no pierde nada, porque el estado está en PostgreSQL y los mensajes esperan en colas de quórum. |
| Escalabilidad | El orquestador es un consumidor más de `q.saga-pedidos`: escala con réplicas (el bloqueo `FOR UPDATE` sobre la fila de la SAGA serializa solo las respuestas del mismo pedido). En la Tarea 7 se escalará con KEDA según la longitud de la cola. |
| Consistencia | Eventual: entre pasos, otros servicios pueden ver estados intermedios (sin aislamiento). Por eso rastreo y notificaciones solo informan estados finales como definitivos. |

## Cumplimiento
- La prueba de carga con fallas termina con 0 SAGA en estado no final y con tantos cupos liberados como SAGA compensadas (`services/scripts/verificar.sh`).
- `scripts/demo-saga.sh` muestra las transiciones de un pedido feliz, uno sin cupo y uno compensado.
- Revisar esta decisión si el flujo crece con plazos y reglas largas (por ejemplo, devoluciones): en ese caso convendría un motor de flujos como AWS Step Functions o Temporal.

## Verificación (Proyecto Final, 2026-12-20)
- Con el consumidor de facturación detenido 5 min y un pod eliminado a la fuerza en pleno vaciado, la
  verificación final dio 0 SAGA en estado no final, 21 325 SAGA compensadas = 21 325 cupos liberados y
  facturas emitidas = pedidos confirmados (189 558), sin duplicados (`chaos/evidencias/consumidor-*`).
- Los conteos de pg_stat_statements de la carga media cuadran con la SAGA: de 36 001 pedidos, 30 448 se
  confirmaron, 1882 fueron rechazados por crédito y 3671 no encontraron vehículo; crédito procesó
  exactamente 3671 compensaciones (C2) para liberar su cupo.
- El orquestador ya escala con KEDA (ADR-0014). En la rampa, su cola llegó a 1527 mensajes (Tarea 7:
  44 262); el nuevo límite de la SAGA en el pico es crédito, con una réplica fija (riesgo R-26).
