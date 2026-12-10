-- Consumidor de facturacion (base svc_facturacion): emite una factura por pedido confirmado.
-- No hay restriccion UNIQUE sobre pedido_id a proposito: la prueba debe demostrar que la
-- idempotencia del consumidor (mensajes_procesados) evita facturas repetidas.
CREATE SEQUENCE IF NOT EXISTS factura_secuencial;
CREATE TABLE IF NOT EXISTS facturas (
  id         bigserial     PRIMARY KEY,
  numero     text          NOT NULL,
  pedido_id  bigint        NOT NULL,
  cliente    text          NOT NULL,
  total      numeric(10,2) NOT NULL,
  message_id uuid          NOT NULL,
  emitida_en timestamptz   NOT NULL DEFAULT clock_timestamp()
);

CREATE OR REPLACE FUNCTION procesar(p_message uuid, p_tipo text, p_datos jsonb)
RETURNS text LANGUAGE plpgsql AS $$
DECLARE
  v_numero text;
BEGIN
  IF p_tipo <> 'PedidoConfirmado' THEN
    RAISE EXCEPTION 'Tipo de mensaje no soportado por facturacion: %', p_tipo USING ERRCODE = '22023';
  END IF;
  v_numero := '001-001-' || lpad(nextval('factura_secuencial')::text, 9, '0');
  INSERT INTO facturas (numero, pedido_id, cliente, total, message_id)
  VALUES (v_numero, (p_datos ->> 'pedido_id')::bigint, p_datos ->> 'cliente',
          (p_datos ->> 'total')::numeric, p_message);
  RETURN v_numero;
END $$;
