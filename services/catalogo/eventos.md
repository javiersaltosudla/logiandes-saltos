# Catalogo de eventos y comandos del flujo de pedido (version 1)

Sobre comun de todos los mensajes (JSON, `content_type=application/json`, `delivery_mode=2`):

```json
{ "id_evento": "uuid = message_id AMQP", "tipo": "PedidoCreado", "version": 1, "origen": "pedidos",
  "fecha": "2026-12-09T15:04:31.123Z", "correlacion": 1001, "datos": { ... } }
```

Reglas: los eventos se nombran en pasado y tienen un unico dueno; los comandos los envia solo el orquestador.
Un cambio incompatible crea la version 2 del esquema; los consumidores rechazan versiones que no conocen (DLQ).

| Mensaje | Clase | Productor | Exchange | Clave de enrutamiento | Consumidores | Datos | Esquema |
|---|---|---|---|---|---|---|---|
| PedidoCreado | evento | pedidos | logiandes.eventos | `pedido.creado` | rastreo | pedido_id, cliente, destino, total | [v1](esquemas/PedidoCreado.v1.json) |
| ReservarCupo | comando | pedidos (orquestador) | logiandes.comandos | `credito.reservar-cupo` | credito | pedido_id, cliente, monto | [v1](esquemas/ReservarCupo.v1.json) |
| CupoReservado | evento | credito | logiandes.eventos | `credito.cupo-reservado` | orquestador | pedido_id, cliente, monto | [v1](esquemas/CupoReservado.v1.json) |
| CupoRechazado | evento | credito | logiandes.eventos | `credito.cupo-rechazado` | orquestador | pedido_id, cliente, monto, disponible | [v1](esquemas/CupoRechazado.v1.json) |
| AsignarVehiculo | comando | pedidos (orquestador) | logiandes.comandos | `despacho.asignar-vehiculo` | despacho | pedido_id, destino | [v1](esquemas/AsignarVehiculo.v1.json) |
| VehiculoAsignado | evento | despacho | logiandes.eventos | `despacho.vehiculo-asignado` | orquestador, rastreo | pedido_id, vehiculo, destino | [v1](esquemas/VehiculoAsignado.v1.json) |
| VehiculoNoDisponible | evento | despacho | logiandes.eventos | `despacho.vehiculo-no-disponible` | orquestador | pedido_id, destino, motivo | [v1](esquemas/VehiculoNoDisponible.v1.json) |
| LiberarCupo | comando | pedidos (orquestador) | logiandes.comandos | `credito.liberar-cupo` | credito | pedido_id, cliente, monto | [v1](esquemas/LiberarCupo.v1.json) |
| CupoLiberado | evento | credito | logiandes.eventos | `credito.cupo-liberado` | orquestador | pedido_id, cliente, monto | [v1](esquemas/CupoLiberado.v1.json) |
| PedidoConfirmado | evento | pedidos | logiandes.eventos | `pedido.confirmado` | rastreo, facturacion, notificaciones | pedido_id, cliente, destino, total, vehiculo | [v1](esquemas/PedidoConfirmado.v1.json) |
| PedidoCancelado | evento | pedidos | logiandes.eventos | `pedido.cancelado` | rastreo, notificaciones | pedido_id, cliente, motivo, compensado | [v1](esquemas/PedidoCancelado.v1.json) |

Nota: notificaciones solo recibe PedidoConfirmado y PedidoCancelado; rastreo recibe todos los pedido.* y VehiculoAsignado.
