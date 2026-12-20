# Runbook: API de pedidos, quema del presupuesto por latencia (> 400 ms)

**Qué significa.** Más del 1,44 % (page) o del 0,6 % (ticket) de las solicitudes a `pedidos-api` tarda
400 ms o más (medido en el gateway). El objetivo es que el 99,9 % responda en menos de 400 ms.

## 1. Confirmar
1. Tablero **LogiAndes - Operacion**: *Latencia p50/p95/p99* y *p95 de las consultas principales a PostgreSQL*.
2. Si sube la latencia de los spans `SELECT crear_pedido` / `SELECT pedido_y_saga` → el cuello está en la base.
   Si la base está estable y sube el p95 del servicio → CPU del pod o colas de conexiones.
3. Grafana → Explore → Tempo: buscar trazas de `pedidos-api` con duración `> 400ms` y abrir una.

## 2. Acciones
| Causa probable | Comprobación | Acción |
|---|---|---|
| CPU al límite en `pedidos-api` | tablero *LogiAndes - Escalado*, panel CPU (% del request) | verificar que el HPA esté escalando; si está en el máximo, subir `maxReplicas` |
| Consultas lentas | `data/scripts/latencia-consultas.sh` (media y máximo por consulta) | revisar bloqueos: `SELECT * FROM pg_stat_activity WHERE wait_event IS NOT NULL` |
| Failover de la base en curso | `patronictl ... list` (ver runbook de disponibilidad) | esperar; la latencia vuelve sola en < 1 min |
| Nodo saturado | panel *CPU por nodo* | vaciar el nodo ruidoso o redistribuir con `kubectl rollout restart` |

## 3. Cerrar
Igual que el runbook de disponibilidad: registrar inicio, causa, presupuesto consumido y acción preventiva.
