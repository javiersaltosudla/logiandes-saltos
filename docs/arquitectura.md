# Arquitectura final de LogiAndes (Proyecto Final)

Documento consolidado al cierre del curso (2026-12-19). Resume **qué** se construyó, **por qué** (ADR) y
**cómo se comprueba** (evidencias y comandos). El detalle de cada tarea está en su carpeta y en los ADR.

## 1. Objetivos de calidad (Tarea 1)
| Atributo | Objetivo | Dónde se verifica |
|---|---|---|
| Disponibilidad de la API de pedidos | SLO 99,9 % en 30 días (presupuesto 0,1 % ≈ 43 min/mes) | Tablero «LogiAndes - Operacion», alertas `PedidosDisponibilidad*` |
| Latencia de la API de pedidos | 99,9 % de solicitudes < 400 ms (se reporta el p95) | Mismo tablero, alertas `PedidosLatencia*` |
| Recuperación de la API y de la base | RTO ≤ 15 min, RPO ≤ 1 min | Experimentos 1 y 2 (`chaos/`) |
| Facturación | RTO ≤ 4 h, 0 comprobantes perdidos | Experimento 3 (`chaos/`) |
| Rastreo | 99 % de posiciones visibles en < 30 s; RTO ≤ 1 h | Escalado de rastreo (ADR-0014) |
| Elasticidad | Sin degradación a 3× la carga media (50 → 150 pedidos/s) | Rampa del PF (`load/`) |
| Costo | ≤ US$6,5 por 1000 envíos | `finops/costos.py` |

## 2. Vistas C4
`docs/diagramas/workspace.dsl` (Structurizr DSL): **Contexto** (nivel 1), **Contenedores** (nivel 2) y
**Despliegue** del laboratorio (nodos, zonas y redes). Se abren con Structurizr Lite (ver README).

## 3. Contenedores y decisiones
| Contenedor | Tecnología | Decisión |
|---|---|---|
| Borde | Nginx + ModSecurity + OWASP CRS 4.25, 3 réplicas detrás de un NLB interno | ADR-0013, ADR-0016 |
| Identidad | Keycloak 26.8 (código + PKCE para el portal, credenciales de cliente para integraciones) | ADR-0012 |
| Malla | Istio 1.32, mTLS estricto, autorización por identidad y validación del JWT en el proxy | ADR-0011, ADR-0012 |
| Pedidos + orquestador de la SAGA | Python; outbox con relevo; orquestador con KEDA (2 a 4) | ADR-0009, ADR-0014 |
| Crédito, despacho, rastreo, facturación, notificaciones | Consumidores idempotentes (`mensajes_procesados`), reintentos 5 s / 30 s / 2 min y DLQ | ADR-0009, ADR-0010 |
| Bus | RabbitMQ 4.4, 3 nodos, colas de quórum, TLS | ADR-0010 |
| Base transaccional | PostgreSQL 16 + Patroni + etcd, 3 nodos en 2 zonas, síncrona por quórum; una base por servicio | ADR-0006 |
| Respaldos | pgBackRest: repo1 en S3 y repo2 en PGSTY Silo (EC:2, SSE-KMS con KES + OpenBao) | ADR-0007, ADR-0008 |
| Escalado | HPA (API) y KEDA (consumidores y orquestador) | ADR-0014 |
| Observabilidad | Prometheus + Alertmanager + Grafana, Loki + Alloy, OpenTelemetry + Tempo | ADR-0015 |

## 4. Despliegue
Una región (us-east-1) y dos zonas. Subredes públicas (bastión, NAT), de aplicación (k8s1–k8s3, app-1, NLB)
y de datos (pg1–pg3, pgproxy, mq1–mq3, storage). Nada es accesible desde Internet salvo el bastión por SSH
desde la IP del administrador. Todo se crea con OpenTofu y scripts desde un solo repositorio:

```bash
make preflight && make up      # despliegue completo con tiempo por fase (RTO de pérdida total del sitio)
make test                      # prueba de humo de todo el sistema
make down                      # destrucción
```

## 5. Flujo de un pedido (extremo a extremo)
1. El usuario inicia sesión en Keycloak por el portal (código + PKCE) y recibe un JWT.
2. `POST /api/pedidos` llega al NLB, a una réplica del borde (TLS, WAF, límite de tasa) y, por mTLS, a
   pedidos-api, cuyo proxy valida el JWT y el rol.
3. pedidos-api guarda el pedido, el estado de la SAGA y el mensaje `PedidoCreado` (con el `traceparent`)
   en **una** transacción; responde 201.
4. El relevo publica el mensaje en RabbitMQ con confirmación; el orquestador pide el cupo a crédito y el
   vehículo a despacho; al confirmarse, facturación emite la factura y notificaciones avisa al cliente.
5. Todo el recorrido es **una traza** en Tempo (el contexto viaja en el outbox y en las cabeceras AMQP) y
   cada línea de registro lleva su `trace_id`. Se demuestra con `make e2e`.

## 6. Resiliencia (resumen; detalle en `chaos/README.md`)
| Experimento | Objetivo T1 | Resultado medido |
|---|---|---|
| Vaciado del nodo k8s2 con carga | RTO ≤ 15 min | [completar con `chaos/evidencias/nodo-*/resumen.txt`] |
| kill -9 del primario de PostgreSQL | RTO ≤ 15 min, RPO ≤ 1 min | [completar con `chaos/evidencias/primario-*`] |
| Consumidor de facturación detenido 5 min | 0 comprobantes perdidos | [completar con `chaos/evidencias/consumidor-*`] |
| Restauración desde repo2 | integridad | [completar con `data/evidencias/restauracion-pf-*`] |
| Reconstrucción total (`make up`) | RTO de pérdida total | [completar con `infra/evidencias/despliegue-*`] |

## 7. Operación
- Tablero «LogiAndes - Operacion»: SLI, presupuesto restante, consumo, colas y DLQ, réplicas, WAF 403 y 429,
  capa de datos y registros enlazados a trazas.
- Alertas por consumo del presupuesto (page 14,4× en 1 h y 5 min; ticket 6× en 6 h y 30 min) con runbooks
  en `docs/runbooks/`.

## 8. Riesgos
Matriz final en `docs/revision-well-architected.md` (sección «Matriz final»): estado de R-01 a R-25.
