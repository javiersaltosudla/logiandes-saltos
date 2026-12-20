-- Proyecto Final: contexto de la traza distribuida en el outbox (W3C traceparent).
-- Se aplica en las bases que PUBLICAN (pedidos, credito, despacho), despues de 02-outbox.sql.
-- El servicio fija set_config('logiandes.traceparent', '<traceparent>', true) dentro de la transaccion;
-- cada INSERT del outbox (funcion outbox_agregar, sin cambios) toma ese valor por defecto. El relevo lo
-- lee y lo envia en la cabecera "traceparent" del mensaje AMQP.
ALTER TABLE outbox ADD COLUMN IF NOT EXISTS contexto text
  DEFAULT nullif(current_setting('logiandes.traceparent', true), '');
