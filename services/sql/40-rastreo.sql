-- Consumidor de rastreo (base svc_rastreo): estado visible del envio para el portal.
CREATE TABLE IF NOT EXISTS seguimiento (
  pedido_id      bigint      PRIMARY KEY,
  estado         text        NOT NULL,
  vehiculo       text,
  actualizado_en timestamptz NOT NULL DEFAULT clock_timestamp()
);
-- Efecto por mensaje (sin restriccion de unicidad a proposito: la verificacion busca duplicados).
CREATE TABLE IF NOT EXISTS eventos_seguimiento (
  id          bigserial   PRIMARY KEY,
  message_id  uuid        NOT NULL,
  pedido_id   bigint      NOT NULL,
  tipo        text        NOT NULL,
  recibido_en timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE OR REPLACE FUNCTION procesar(p_message uuid, p_tipo text, p_datos jsonb)
RETURNS text LANGUAGE plpgsql AS $$
DECLARE
  v_pedido bigint := (p_datos ->> 'pedido_id')::bigint;
  v_estado text := CASE p_tipo WHEN 'PedidoCreado' THEN 'REGISTRADO'
                               WHEN 'VehiculoAsignado' THEN 'VEHICULO_ASIGNADO'
                               WHEN 'PedidoConfirmado' THEN 'CONFIRMADO'
                               WHEN 'PedidoCancelado' THEN 'CANCELADO' END;
BEGIN
  IF v_estado IS NULL THEN
    RAISE EXCEPTION 'Tipo de mensaje no soportado por rastreo: %', p_tipo USING ERRCODE = '22023';
  END IF;
  INSERT INTO eventos_seguimiento (message_id, pedido_id, tipo) VALUES (p_message, v_pedido, p_tipo);
  -- Los eventos pueden llegar desordenados (consumidores competidores): un estado final no retrocede.
  INSERT INTO seguimiento (pedido_id, estado, vehiculo) VALUES (v_pedido, v_estado, p_datos ->> 'vehiculo')
  ON CONFLICT (pedido_id) DO UPDATE
     SET estado = CASE WHEN seguimiento.estado IN ('CONFIRMADO', 'CANCELADO') THEN seguimiento.estado
                       WHEN seguimiento.estado = 'VEHICULO_ASIGNADO' AND EXCLUDED.estado = 'REGISTRADO' THEN seguimiento.estado
                       ELSE EXCLUDED.estado END,
         vehiculo = COALESCE(EXCLUDED.vehiculo, seguimiento.vehiculo),
         actualizado_en = clock_timestamp();
  RETURN v_estado;
END $$;
