# Runbooks de LogiAndes

Cada alerta de `observability/reglas/slo-pedidos.yaml` enlaza uno de estos documentos (`runbook_url`).
Un runbook dice **qué significa la alerta, cómo confirmar el problema y qué hacer primero**. No reemplaza
el análisis posterior (postmortem sin culpables).

| Alerta | Severidad | Runbook |
|---|---|---|
| PedidosDisponibilidadQuemaRapida / QuemaLenta | page / ticket | [slo-disponibilidad.md](slo-disponibilidad.md) |
| PedidosLatenciaQuemaRapida / QuemaLenta | page / ticket | [slo-latencia.md](slo-latencia.md) |
| MensajesEnDLQ | ticket | [dlq.md](dlq.md) |
| ColaDeNegocioAcumulada | ticket | [cola-acumulada.md](cola-acumulada.md) |

**Severidades.** `page`: se gasta el presupuesto de error del mes en unas 50 horas o menos; se atiende de
inmediato. `ticket`: a este ritmo el presupuesto dura unos 5 días; se atiende en horario laboral.

**Comandos base** (WSL, raíz del repositorio, túnel abierto con `make tunel`):

```bash
kubectl -n monitoreo port-forward svc/kps-grafana 3000:80        # tablero "LogiAndes - Operacion"
kubectl -n monitoreo port-forward svc/kps-alertmanager 9093:9093 # alertas activas y silencios
```
