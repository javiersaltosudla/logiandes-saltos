-- Participante T2/C2: cupo de credito de los clientes (base svc_credito).
CREATE TABLE IF NOT EXISTS cupos (
  cliente text          PRIMARY KEY,
  limite  numeric(12,2) NOT NULL CHECK (limite >= 0),
  usado   numeric(12,2) NOT NULL DEFAULT 0 CHECK (usado >= 0)
);

CREATE TABLE IF NOT EXISTS reservas (
  pedido_id   bigint        PRIMARY KEY,
  cliente     text          NOT NULL,
  monto       numeric(10,2) NOT NULL,
  estado      text          NOT NULL CHECK (estado IN ('RESERVADA', 'LIBERADA')),
  creada_en   timestamptz   NOT NULL DEFAULT clock_timestamp(),
  liberada_en timestamptz
);

-- Clientes de prueba: 500 con cupo amplio y 5 "en riesgo" sin cupo (provocan CupoRechazado).
INSERT INTO cupos (cliente, limite)
SELECT 'CLI-' || lpad(g::text, 4, '0'), 1000000 FROM generate_series(1, 500) AS g
ON CONFLICT DO NOTHING;
INSERT INTO cupos (cliente, limite)
SELECT 'CLI-RIESGO-' || lpad(g::text, 2, '0'), 0 FROM generate_series(1, 5) AS g
ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION procesar(p_message uuid, p_tipo text, p_datos jsonb)
RETURNS text LANGUAGE plpgsql AS $$
DECLARE
  v_pedido  bigint        := (p_datos ->> 'pedido_id')::bigint;
  v_cliente text          := p_datos ->> 'cliente';
  v_monto   numeric(10,2) := (p_datos ->> 'monto')::numeric;
  c cupos%ROWTYPE;
  r reservas%ROWTYPE;
BEGIN
  IF p_tipo = 'ReservarCupo' THEN
    SELECT * INTO r FROM reservas WHERE pedido_id = v_pedido;
    IF FOUND THEN
      -- Comando repetido con otro message_id: se responde lo mismo sin reservar dos veces.
      PERFORM outbox_agregar('logiandes.eventos', 'credito.cupo-reservado', 'CupoReservado', v_pedido,
        jsonb_build_object('pedido_id', v_pedido, 'cliente', r.cliente, 'monto', r.monto));
      RETURN 'reserva existente';
    END IF;
    SELECT * INTO c FROM cupos WHERE cliente = v_cliente FOR UPDATE;
    IF FOUND AND c.usado + v_monto <= c.limite THEN
      UPDATE cupos SET usado = usado + v_monto WHERE cliente = v_cliente;
      INSERT INTO reservas (pedido_id, cliente, monto, estado) VALUES (v_pedido, v_cliente, v_monto, 'RESERVADA');
      PERFORM outbox_agregar('logiandes.eventos', 'credito.cupo-reservado', 'CupoReservado', v_pedido,
        jsonb_build_object('pedido_id', v_pedido, 'cliente', v_cliente, 'monto', v_monto));
      RETURN 'CupoReservado';
    END IF;
    PERFORM outbox_agregar('logiandes.eventos', 'credito.cupo-rechazado', 'CupoRechazado', v_pedido,
      jsonb_build_object('pedido_id', v_pedido, 'cliente', v_cliente, 'monto', v_monto,
                         'disponible', COALESCE(c.limite - c.usado, 0)));
    RETURN 'CupoRechazado';

  ELSIF p_tipo = 'LiberarCupo' THEN
    -- Compensacion C2, idempotente: liberar algo ya liberado (o inexistente) no cambia el saldo.
    SELECT * INTO r FROM reservas WHERE pedido_id = v_pedido FOR UPDATE;
    IF FOUND AND r.estado = 'RESERVADA' THEN
      UPDATE reservas SET estado = 'LIBERADA', liberada_en = clock_timestamp() WHERE pedido_id = v_pedido;
      UPDATE cupos SET usado = usado - r.monto WHERE cliente = r.cliente;
    END IF;
    PERFORM outbox_agregar('logiandes.eventos', 'credito.cupo-liberado', 'CupoLiberado', v_pedido,
      jsonb_build_object('pedido_id', v_pedido, 'cliente', v_cliente, 'monto', v_monto));
    RETURN 'CupoLiberado';
  END IF;
  RAISE EXCEPTION 'Tipo de mensaje no soportado por credito: %', p_tipo USING ERRCODE = '22023';
END $$;
