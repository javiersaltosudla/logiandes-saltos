# Runbook: API de pedidos, quema del presupuesto de error (disponibilidad)

**Qué significa.** Más del 1,44 % (page) o del 0,6 % (ticket) de las solicitudes del borde a `pedidos-api`
termina en 5xx, tanto en la ventana larga como en la corta. El SLO es 99,9 % en 30 días.

**Impacto.** Los clientes no pueden registrar pedidos o reciben errores. Cada minuto en este estado gasta
presupuesto del mes.

## 1. Confirmar (2 minutos)
1. Tablero **LogiAndes - Operacion**: paneles *Tasa de error*, *Solicitudes por código* y *Réplicas listas*.
2. ¿Qué código domina?
   - **503** con `upstream connect error` → no hay réplicas sanas de `pedidos-api` (o están reiniciando).
   - **500** → error de la aplicación o de la base de datos.
   - **504** → la base de datos o un servicio dependiente no responde a tiempo.
3. Registros: en Grafana → Explore → Loki: `{namespace="logiandes", app="pedidos-api"} |= "ERROR"`.
   Clic en `trace_id` abre la traza y muestra en qué paso falló.

## 2. Mitigar primero, investigar después
| Causa probable | Comprobación | Acción |
|---|---|---|
| Réplicas caídas o en CrashLoop | `kubectl -n logiandes get pods -l app=pedidos-api -o wide` | `kubectl -n logiandes describe pod ...`; si fue un despliegue reciente: `kubectl -n logiandes rollout undo deploy/pedidos-api` |
| Nodo perdido o vaciado | `kubectl get nodes` | `kubectl uncordon <nodo>`; verificar que el HPA tenga margen (`kubectl -n logiandes get hpa`) |
| Base de datos sin primario | `ssh logiandes-pg1 'sudo -u postgres patronictl -c /etc/patroni/patroni.yml list'` | Esperar el failover automático (≈ 30 s). Si no hay líder tras 2 min: revisar etcd y escalar a Datos |
| Saturación | panel *Solicitudes por segundo* vs HPA en su máximo | subir `maxReplicas` temporalmente; revisar `Pods en Pending` |

## 3. Cerrar
- La alerta se resuelve sola cuando la ventana corta baja del umbral.
- Registrar: hora de inicio, causa, presupuesto gastado (panel *Presupuesto de error restante*) y acción
  preventiva en `docs/revision-well-architected.md` si cambia algún riesgo.
