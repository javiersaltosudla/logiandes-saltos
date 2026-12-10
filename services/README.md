# Servicios de LogiAndes (Tarea 5)

Una imagen Python 3.12 (`Dockerfile`) para todos los servicios; el comando elige el proceso.

| Proceso | Módulo | Nodo | Función |
|---|---|---|---|
| pedidos-api | `logiandes.api` | app-1 | POST /pedidos: pedido + SAGA + outbox en **una** transacción (`crear_pedido`) |
| pedidos-relevo, credito-relevo, despacho-relevo | `logiandes.relevo` | app-1 | Publican el outbox con confirmación de publicación (`FOR UPDATE SKIP LOCKED`) |
| orquestador | `logiandes.consumidor` (SERVICIO=pedidos) | app-1 | Máquina de estados de la SAGA (`sql/10-pedidos.sql`, función `procesar`) |
| credito, despacho | `logiandes.consumidor` | app-1 | Participantes de la SAGA (T2/C2 y T3) |
| rastreo ×2, facturacion ×2, notificaciones | `logiandes.consumidor` | app-2 | Consumidores idempotentes |

Todos los consumidores: ack manual tras el COMMIT, prefetch 20, `message_id` en `mensajes_procesados` dentro de la misma transacción que el efecto, reintentos 5 s / 30 s / 2 min y DLQ.

Orden: `scripts/preparar-bases.sh` → `scripts/desplegar-servicios.sh` → `scripts/demo-saga.sh` → `scripts/prueba-fallas.sh` → `scripts/verificar.sh`.
Catálogo de mensajes: `catalogo/eventos.md` y `catalogo/esquemas/*.v1.json`.
