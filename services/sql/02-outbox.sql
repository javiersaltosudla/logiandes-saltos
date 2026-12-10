-- Patron outbox. Se aplica en las bases de los servicios que PUBLICAN (pedidos, credito, despacho).
-- El evento se escribe en la misma transaccion que el cambio de negocio; el relevo lo publica en
-- RabbitMQ con confirmacion (publisher confirms) y solo entonces marca enviado_en.
CREATE TABLE IF NOT EXISTS outbox (
  id          uuid        PRIMARY KEY DEFAULT gen_random_uuid(),  -- message_id del mensaje AMQP
  exchange    text        NOT NULL,                               -- logiandes.eventos | logiandes.comandos
  clave       text        NOT NULL,                               -- clave de enrutamiento
  tipo        text        NOT NULL,                               -- PedidoCreado, ReservarCupo...
  version     int         NOT NULL DEFAULT 1,                     -- version del esquema del mensaje
  correlacion bigint      NOT NULL,                               -- pedido_id (identifica la SAGA)
  payload     jsonb       NOT NULL,                               -- sobre completo del mensaje
  creado_en   timestamptz NOT NULL DEFAULT clock_timestamp(),
  enviado_en  timestamptz,
  intentos    int         NOT NULL DEFAULT 0
);
-- El relevo solo recorre lo pendiente: indice parcial pequeno aunque la tabla crezca.
CREATE INDEX IF NOT EXISTS outbox_pendientes ON outbox (creado_en) WHERE enviado_en IS NULL;

-- Agrega un mensaje al outbox con el sobre del catalogo:
-- { id_evento, tipo, version, origen, fecha, correlacion, datos }
CREATE OR REPLACE FUNCTION outbox_agregar(p_exchange text, p_clave text, p_tipo text,
                                          p_correlacion bigint, p_datos jsonb)
RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE
  v_id uuid := gen_random_uuid();
BEGIN
  INSERT INTO outbox (id, exchange, clave, tipo, version, correlacion, payload)
  VALUES (v_id, p_exchange, p_clave, p_tipo, 1, p_correlacion,
          jsonb_build_object('id_evento', v_id, 'tipo', p_tipo, 'version', 1,
                             'origen', replace(current_database(), 'svc_', ''),
                             'fecha', to_char(clock_timestamp() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
                             'correlacion', p_correlacion, 'datos', p_datos));
  RETURN v_id;
END $$;
