# Mensajería de LogiAndes (Tarea 5)

Clúster RabbitMQ 4.4 de tres nodos (`mq1` 10.0.21.40 y `mq3` 10.0.21.41 en us-east-1a; `mq2` 10.0.22.40 en us-east-1b), creado con OpenTofu (`infra/modules/messaging`, `enable_messaging = true`) y levantado con Docker Compose.

| Ruta | Contenido |
|---|---|
| `config/rabbitmq.conf` | Formación del clúster (classic_config), AMQP solo con TLS (5671), consola HTTPS (15671), Prometheus (15692), colas de quórum por defecto |
| `definiciones/generar.py` → `topologia.json` | Topología como código: 5 exchanges, 30 colas de quórum, 51 bindings y 10 políticas (delivery-limit 5, DLX por dominio con dead-lettering at-least-once y reintentos con TTL de 5 s, 30 s y 2 min) |
| `compose/docker-compose.yml` | Nodo RabbitMQ (red del host) y Prometheus (perfil `monitoreo`, solo en mq1) |
| `prometheus/` | Recolección de métricas por cola y alertas `MensajesEnDLQ`, `ColaDeNegocioAcumulada` y `NodoRabbitMQCaido` |
| `scripts/` | Certificados, secretos, despliegue, configuración (usuarios y permisos) y evidencia del clúster |

Orden: `generar-secretos.sh` → `generar-tls-mensajeria.sh` → `desplegar-nodos.sh` → `configurar-cluster.sh` → `estado-cluster.sh`.

Consola: `ssh -N -L 15671:localhost:15671 logiandes-mq1` y abrir https://localhost:15671 (usuario `admin`). Prometheus: `ssh -N -L 9090:localhost:9090 logiandes-mq1` y abrir http://localhost:9090/alerts.

Ni la cookie de Erlang ni las contraseñas ni las llaves TLS están en Git (`messaging/tls/`, `messaging/secretos/` y `~/.logiandes-servicios.env`).
