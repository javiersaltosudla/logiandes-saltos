# scaling/ - Escalado automático (Tarea 7)

| Archivo | Contenido |
|---|---|
| `valores/` | Valores de Helm: `kube-prometheus-stack.yaml` (96.2.2), `prometheus-adapter.yaml` (5.4.4, regla `http_requests_per_second`), `keda.yaml` (2.21.1) |
| `hpa-pedidos-api.yaml` | HPA `autoscaling/v2`: CPU del contenedor `servicio` 60 % y 30 solicitudes/s por pod; 2 a 6 réplicas |
| `keda/` | `TriggerAuthentication` (Secret `keda-rabbitmq`, fuera de Git) y un `ScaledObject` por consumidor |
| `ajustes/` | Ajustes del Paso 5 (A1 anticipar el pico, A2 estabilizar, A3 menos arranques en frío) |
| `kustomization.yaml` | `kubectl apply -k scaling/`; los ajustes se activan con `aplicar-ajuste.sh` |
| `crear-secretos-escalado.sh` | Usuario `keda-monitor` en RabbitMQ (solo lectura de estadísticas), Secret de KEDA y Secret de Grafana |
| `instalar-plataforma.sh` | Instala Prometheus, Grafana, el adaptador y KEDA con Helm, y aplica `observability/` |
| `verificar.sh` | `metricas`, `hpa` o `keda`: comprueba que cada pieza lee sus métricas |
| `dimensionar.py` | Requests y limits a partir del consumo medido (escribe `k8s/base/recursos/`) |
| `capacidad.sh` | CPU y memoria libres, réplicas de pedidos-api que caben y conexiones a PostgreSQL (`--db`) |
| `arranque-en-frio.sh` | Mide de 0 réplicas a factura emitida |
| `evidencias/` | Salidas de las mediciones (sin secretos) |
