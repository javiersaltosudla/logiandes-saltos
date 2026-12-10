-- Consumidor de notificaciones (base svc_notificaciones): aviso al cliente (simulado).
CREATE TABLE IF NOT EXISTS notificaciones (
  id         bigserial   PRIMARY KEY,
  pedido_id  bigint      NOT NULL,
  tipo       text        NOT NULL,
  canal      text        NOT NULL,
  mensaje    text        NOT NULL,
  message_id uuid        NOT NULL,
  enviada_en timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE OR REPLACE FUNCTION procesar(p_message uuid, p_tipo text, p_datos jsonb)
RETURNS text LANGUAGE plpgsql AS $$
DECLARE
  v_pedido bigint := (p_datos ->> 'pedido_id')::bigint;
  v_texto  text;
BEGIN
  v_texto := CASE p_tipo
    WHEN 'PedidoConfirmado' THEN format('Su pedido %s fue confirmado; vehiculo %s', v_pedido, p_datos ->> 'vehiculo')
    WHEN 'PedidoCancelado'  THEN format('Su pedido %s fue cancelado: %s', v_pedido, p_datos ->> 'motivo')
  END;
  IF v_texto IS NULL THEN
    RAISE EXCEPTION 'Tipo de mensaje no soportado por notificaciones: %', p_tipo USING ERRCODE = '22023';
  END IF;
  INSERT INTO notificaciones (pedido_id, tipo, canal, mensaje, message_id)
  VALUES (v_pedido, p_tipo, 'correo', v_texto, p_message);
  RETURN 'enviada';
END $$;
