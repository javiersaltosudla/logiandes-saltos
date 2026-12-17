
## Escalado automático (Tarea 7)
Dos nodos k3s (k8s1 y k8s2). La API de pedidos escala con un HPA (CPU del contenedor y solicitudes/s por pod, vía Prometheus Adapter) y los consumidores de facturación, rastreo y notificaciones con KEDA (longitud de su cola en RabbitMQ; facturación y notificaciones pueden bajar a cero). Requests y limits medidos con carga real. Pruebas de rampa, pico y sostenida con k6 desde app-1, a través del borde de la Tarea 6. Decisión en ADR-0014.

| Ruta | Descripción |
|---|---|
| `scaling/` | HPA, ScaledObjects y TriggerAuthentication de KEDA, valores de Helm (kube-prometheus-stack, Prometheus Adapter, KEDA), ajustes del Paso 5 y scripts (instalación, secretos, dimensionamiento, capacidad, arranque en frío) |
| `load/` | Perfiles de k6 (humo, moderada, rampa, pico, sostenida), registro cada 15 s, resumen y resultados |
| `observability/` | PodMonitor de los sidecars de Istio y tablero «LogiAndes - Escalado» de Grafana como código |
| `k8s/base/recursos/` | Requests y limits de cada contenedor (generados por `scaling/dimensionar.py`) |

```bash
k8s/scripts/herramientas.sh                       # + Helm
scaling/crear-secretos-escalado.sh && source ~/.logiandes-servicios.env
scaling/instalar-plataforma.sh                    # Prometheus, Grafana, Prometheus Adapter, KEDA, observability/
load/preparar-generador.sh                        # k6 en app-1 y prueba de humo
load/ejecutar.sh moderada && scaling/dimensionar.py --desde ... --hasta ...   # Paso 1
kubectl apply -k k8s && kubectl apply -k scaling  # Pasos 1 a 3
load/ejecutar.sh rampa|pico|sostenida             # Paso 4
scaling/aplicar-ajuste.sh A1|A2|A3 && load/ejecutar.sh pico ajuste-A1   # Paso 5
```
