# Runbook: cola de negocio acumulada

**Qué significa.** Una cola de negocio tiene más de 5000 mensajes listos durante 10 minutos: los
consumidores no procesan al ritmo en que llegan, o están detenidos.

## 1. Confirmar
1. Panel *Longitud de las colas* y *Réplicas listas por servicio*: ¿el consumidor tiene réplicas?
2. `kubectl -n logiandes get scaledobject` (KEDA): ¿está en pausa (`autoscaling.keda.sh/paused-replicas`)
   o en su máximo?
3. Registros del consumidor: errores de conexión con la base o con RabbitMQ.

## 2. Acciones
| Causa | Acción |
|---|---|
| Consumidor en pausa (por ejemplo, tras un experimento) | `kubectl -n logiandes annotate scaledobject <so> autoscaling.keda.sh/paused-replicas-` |
| KEDA en el máximo de réplicas | subir `maxReplicaCount` temporalmente o aceptar el drenaje si es un pico conocido |
| Base de datos lenta o sin primario | ver runbook de latencia; los mensajes esperan sin perderse (colas quorum) |

Los mensajes **no se pierden** mientras esperan: las colas son quorum con 3 réplicas y los publicadores
usan confirmaciones. El riesgo es el retraso (facturas y notificaciones tardías), no la pérdida.
