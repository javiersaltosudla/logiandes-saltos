# logiandes-saltos

Documento vivo de arquitectura de la plataforma logística **LogiAndes** (caso didáctico) para la asignatura Arquitectura de Soluciones en la Nube, UDLA.

## Información

- **Diplomado en Infraestructura y Arquitectura Cloud**
- **Arquitectura de Soluciones en la Nube**
- **Elaborado por:** Javier Sebastián Saltos Vaca

## Contenido
| Ruta | Descripción |
|---|---|
| `Makefile` | Punto de entrada único del Proyecto Final: `make preflight`, `up`, `test`, `down`, `e2e`, `respaldo`, `experimentos`, `carga`, `costos` |
| `docs/arquitectura.md` | Documento de arquitectura final (Proyecto Final): objetivos, contenedores, despliegue, flujo, resiliencia y operación |
| `docs/diagramas/workspace.dsl` | Diagramas C4 de contexto, contenedores y despliegue como código (Structurizr DSL) |
| `docs/runbooks/` | Runbooks enlazados desde cada alerta |
| `docs/adr/` | Registros de decisiones arquitectónicas (formato Nygard ampliado) |
| `docs/revision-well-architected.md` | Resultado de la revisión con AWS Well-Architected Tool |
| `docs/img/` | Diagramas exportados y evidencias |
| `docs/evidencias/tarea2/` | Salidas de validación, plan/apply y prueba de falla (Tarea 2) |
| `infra/` | Infraestructura como código con OpenTofu: módulos `network`, `compute` y `database`, entorno `dev` y `bootstrap` (estado remoto y bucket de respaldos) |
| `data/` | Capa de datos (Tarea 3): configuración de Patroni, etcd, HAProxy y pgBackRest, scripts de prueba y evidencias |
| `storage/` | Almacenamiento de objetos (Tarea 4): Silo distribuido con EC:2 y TLS, KES + OpenBao, políticas IAM y scripts |
| `messaging/` | Mensajería (Tarea 5): clúster RabbitMQ 4.x de tres nodos, topología como código (exchanges, colas de quórum, bindings, políticas, DLX), TLS, usuarios por servicio y alertas de Prometheus |
| `services/` | Servicios (Tarea 5): pedidos (productor con outbox y orquestador de la SAGA), crédito, despacho, rastreo, facturación y notificaciones (consumidores idempotentes), catálogo de eventos, SQL y pruebas de carga con fallas |

## Cómo ver los diagramas
Requiere Docker.

Desde la raíz del repositorio, ejecutar:

```bash
docker run -it --rm -p 8080:8080 -v "$PWD/docs/diagramas:/usr/local/structurizr" structurizr/structurizr local
```

Abrir http://localhost:8080. (Si se utiliza PowerShell, reemplazar `$PWD` por `${PWD}`.)

## Decisiones vigentes
- ADR-0001 Estilo arquitectónico: arquitectura basada en servicios
- ADR-0002 Recuperación ante desastres diferenciada por servicio
- ADR-0003 Modelo de despliegue: AWS us-east-1 + us-east-2, WMS on-premise (híbrido)
- ADR-0004 Mensajería asíncrona (broker reemplazado por ADR-0010)
- ADR-0005 Acceso administrativo mediante bastión con llaves SSH
- ADR-0006 Modo de replicación de la base transaccional
- ADR-0007 Residencia de los datos y custodia de las claves
- ADR-0008 Almacenamiento de objetos con PGSTY Silo (MinIO archivado)
- ADR-0009 Coordinación de la SAGA del pedido: orquestación (Parallel Saga)
- ADR-0010 Broker de mensajería: RabbitMQ 4.x con colas de quórum
- ADR-0011 Malla de servicios: Istio 1.32 con sidecar y mTLS estricto
- ADR-0012 Ubicación de la validación del JWT: en el proxy de la malla junto a cada servicio
- ADR-0013 OWASP CRS en bloqueo con nivel de paranoia 1 y exclusiones acotadas
- ADR-0014 Estrategia de escalado automático: HPA para la API y KEDA para los consumidores (actualizado en el PF)
- ADR-0015 Observabilidad con métricas, registros y trazas correlacionados, y alertas por consumo del presupuesto de error
- ADR-0016 Borde replicado detrás de un balanceador de red interno

Índice con el estado vigente de cada decisión: `docs/adr/README.md`.

## Infraestructura (Tarea 2)
Requisitos: OpenTofu >= 1.10, AWS CLI v2 con credenciales configuradas y una clave `~/.ssh/logiandes_ed25519`.

```bash
# 1. Una sola vez: bucket del estado remoto
cd infra/bootstrap && tofu init && tofu apply
# Copiar la salida state_bucket en infra/envs/dev/backend.tf

# 2. Entorno dev
cd ../envs/dev
cp terraform.tfvars.example terraform.tfvars   # completar admin_cidr
export TF_VAR_state_passphrase='<frase de al menos 16 caracteres>'
tofu init && tofu plan && tofu apply

# 3. Destruir cuando no se use
tofu destroy
```

La frase de paso del estado, `terraform.tfvars` y las claves privadas nunca se versionan.

## Capa de datos (Tarea 3)
Ruta A: PostgreSQL 16 con Patroni y etcd en tres VM de las subredes de datos, HAProxy (5432 lectura-escritura, 5433 solo lectura) y pgBackRest hacia S3 con cifrado. Detalle en `data/README.md`.

```bash
# Desde la raíz del repositorio
(cd infra/bootstrap && tofu apply)          # 1. bucket de respaldos: salida pgbackrest_bucket
./data/scripts/generar-tls.sh               # 2. certificados TLS de laboratorio (data/tls, fuera de Git)
source ~/.logiandes-secretos.env            # 3. secretos como variables de entorno (fuera de Git)
(cd infra/envs/dev && tofu apply)           # 4. entorno dev con la capa de datos
```

## Almacenamiento de objetos (Tarea 4)
El proyecto comunitario MinIO está archivado y sin imágenes publicadas; se usa su fork **PGSTY Silo** (ADR-0008): cuatro nodos con EC:2 y TLS, cifrado SSE-KMS con KES y OpenBao (fork de Vault), buckets `pg-backups`, `documentos` y `evidencias`, y pgBackRest como `repo2`. Procedimiento y pruebas en `storage/README.md`; residencia de los datos en ADR-0007.

## Integración asíncrona y SAGA (Tarea 5)
Clúster RabbitMQ 4.4 de tres nodos (mq1 y mq3 en us-east-1a, mq2 en us-east-1b) con colas de quórum, TLS y un usuario por servicio. El servicio de pedidos escribe cada pedido y sus mensajes en la misma transacción (outbox) y un relevo los publica con confirmación. Seis consumidores idempotentes (orquestador, crédito, despacho, rastreo, facturación y notificaciones) usan reintentos de 5 s, 30 s y 2 min y una DLQ por dominio. La SAGA del pedido es orquestada (ADR-0009). Procedimiento en `messaging/README.md` y `services/README.md`; catálogo en `services/catalogo/eventos.md`.

```bash
(cd infra/envs/dev && tofu apply)                          # enable_messaging = true
messaging/scripts/generar-secretos.sh && source ~/.logiandes-servicios.env
messaging/scripts/generar-tls-mensajeria.sh
messaging/scripts/desplegar-nodos.sh && messaging/scripts/configurar-cluster.sh
services/scripts/preparar-bases.sh && services/scripts/desplegar-servicios.sh
services/scripts/prueba-fallas.sh && services/scripts/verificar.sh services/evidencias/verificacion.txt
```

## Tarea 6: borde seguro y comunicación Zero Trust

- `infra/modules/kubernetes/`: nodo k3s (m7i-flex.large) en la subred de aplicación; API y borde solo desde el bastión.
- `k8s/`: Istio 1.32 (mTLS STRICT, autorización por identidad, validación JWT), Keycloak 26.8 (realm `logiandes`) y borde Nginx + ModSecurity + OWASP CRS 4.25 LTS. Ver `k8s/README.md`.
- `services/`: consulta interna de facturas (única llamada síncrona permitida: pedidos-api → facturación) y registro del autor de cada pedido.
- `docs/adr/0011` a `0013`: malla de servicios, ubicación de la validación del JWT y nivel de paranoia del CRS.
- `docs/seguridad/modelo-amenazas.md`: modelo STRIDE inicial y actualizado.
- `docs/diagramas/seguridad-tarea6.png`: arquitectura de seguridad (borde, identidad y malla).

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
scaling/aplicar-ajuste.sh A4 && load/ejecutar.sh pico ajuste-A4   # Paso 5
```

## Proyecto Final: arquitectura integrada, resiliencia y operación
Tres nodos k3s (k8s3 nuevo, zona B, con la observabilidad), borde de 3 réplicas detrás de un NLB interno
(ADR-0016), orquestador de la SAGA con KEDA, trazas distribuidas con OpenTelemetry a través del outbox y de
RabbitMQ, registros en Loki, alertas por consumo del presupuesto de error (ADR-0015), experimentos de
resiliencia y costo por cada 1000 pedidos.

| Ruta | Descripción |
|---|---|
| `observability/` | Valores de Helm (Loki, Tempo, colector OpenTelemetry, Alloy, ajustes de kube-prometheus-stack), reglas de SLO y tablero «LogiAndes - Operacion» |
| `chaos/` | Experimentos con hipótesis y criterio de éxito (nodo, primario, consumidor, latencia), sonda y análisis |
| `finops/` | Precios con fuente y fecha, inventario, costo por capacidad y por cada 1000 pedidos |
| `infra/scripts/` | Despliegue, prueba y destrucción completos con tiempos (`make up/test/down`) |
| `services/logiandes/trazas.py` | Trazas OpenTelemetry y `trace_id` en los registros |

```bash
make preflight && make up         # todo desde cero; registra el tiempo por fase en infra/evidencias/
make test                         # prueba de humo
make e2e                          # pedido de un usuario del portal hasta factura y notificación, con su traza
make respaldo                     # restauración desde repo2 con control de integridad
load/ejecutar.sh moderada exp-nodo & chaos/experimento.sh nodo      # un experimento con carga
make carga && finops/vcpu-solicitada.sh && make costos
make down
```
