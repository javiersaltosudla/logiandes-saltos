-- Servicio de pedidos y orquestador de la SAGA del pedido (base svc_pedidos).
-- La SAGA es orquestada (ADR-0009): su estado se guarda en saga_pedido y cada transicion,
-- junto con el comando o evento siguiente, se escribe en la misma transaccion (outbox).
--
--   T1 Crear pedido (PENDIENTE) --ReservarCupo--> T2 Reservar cupo --AsignarVehiculo--> T3 Asignar vehiculo --> T4 Confirmar
--   CupoRechazado          -> CANCELADO (nada que compensar; C1 cancelar pedido)
--   VehiculoNoDisponible   -> COMPENSANDO --LiberarCupo--> CupoLiberado -> CANCELADO (C2 y C1)

CREATE TABLE IF NOT EXISTS pedidos (
  id             bigserial     PRIMARY KEY,
  cliente        text          NOT NULL,
  destino        text          NOT NULL,
  total          numeric(10,2) NOT NULL CHECK (total > 0),
  estado         text          NOT NULL CHECK (estado IN ('PENDIENTE', 'CONFIRMADO', 'CANCELADO')),
  motivo         text,
  creado_en      timestamptz   NOT NULL DEFAULT clock_timestamp(),
  actualizado_en timestamptz   NOT NULL DEFAULT clock_timestamp()
);

-- Maquina de estados persistida de la SAGA (una fila por pedido).
CREATE TABLE IF NOT EXISTS saga_pedido (
  pedido_id      bigint      PRIMARY KEY REFERENCES pedidos (id),
  estado         text        NOT NULL CHECK (estado IN ('PENDIENTE', 'CUPO_RESERVADO', 'COMPENSANDO',
                                                        'CONFIRMADO', 'CANCELADO')),
  vehiculo       text,
  motivo         text,
  iniciada_en    timestamptz NOT NULL DEFAULT clock_timestamp(),
  actualizada_en timestamptz NOT NULL DEFAULT clock_timestamp()
);

-- Historial de transiciones (auditoria y diagrama de secuencia de un pedido).
CREATE TABLE IF NOT EXISTS saga_transiciones (
  id         bigserial   PRIMARY KEY,
  pedido_id  bigint      NOT NULL,
  desde      text,
  hacia      text        NOT NULL,
  evento     text        NOT NULL,
  message_id uuid,
  en         timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX IF NOT EXISTS saga_transiciones_pedido ON saga_transiciones (pedido_id);

-- T1: crea el pedido, inicia la SAGA y emite PedidoCreado y el comando ReservarCupo (una transaccion).
CREATE OR REPLACE FUNCTION crear_pedido(p_cliente text, p_destino text, p_total numeric)
RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
  v_id bigint;
BEGIN
  INSERT INTO pedidos (cliente, destino, total, estado)
  VALUES (p_cliente, p_destino, p_total, 'PENDIENTE') RETURNING id INTO v_id;
  INSERT INTO saga_pedido (pedido_id, estado) VALUES (v_id, 'PENDIENTE');
  INSERT INTO saga_transiciones (pedido_id, desde, hacia, evento) VALUES (v_id, NULL, 'PENDIENTE', 'CrearPedido');

  PERFORM outbox_agregar('logiandes.eventos', 'pedido.creado', 'PedidoCreado', v_id,
    jsonb_build_object('pedido_id', v_id, 'cliente', p_cliente, 'destino', p_destino, 'total', p_total));
  PERFORM outbox_agregar('logiandes.comandos', 'credito.reservar-cupo', 'ReservarCupo', v_id,
    jsonb_build_object('pedido_id', v_id, 'cliente', p_cliente, 'monto', p_total));
  RETURN v_id;
END $$;

-- Cambia el estado de la SAGA y deja el rastro de la transicion.
CREATE OR REPLACE FUNCTION saga_mover(p_pedido bigint, p_desde text, p_hacia text, p_evento text,
                                      p_message uuid, p_motivo text DEFAULT NULL, p_vehiculo text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  UPDATE saga_pedido
     SET estado = p_hacia, motivo = COALESCE(p_motivo, motivo), vehiculo = COALESCE(p_vehiculo, vehiculo),
         actualizada_en = clock_timestamp()
   WHERE pedido_id = p_pedido;
  INSERT INTO saga_transiciones (pedido_id, desde, hacia, evento, message_id)
  VALUES (p_pedido, p_desde, p_hacia, p_evento, p_message);
END $$;

-- C1 / T4: estado final del pedido y evento publico correspondiente.
CREATE OR REPLACE FUNCTION pedido_finalizar(p_pedido bigint, p_estado text, p_motivo text,
                                            p_vehiculo text, p_compensado boolean)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  r pedidos%ROWTYPE;
BEGIN
  UPDATE pedidos SET estado = p_estado, motivo = p_motivo, actualizado_en = clock_timestamp()
   WHERE id = p_pedido RETURNING * INTO r;
  IF p_estado = 'CONFIRMADO' THEN
    PERFORM outbox_agregar('logiandes.eventos', 'pedido.confirmado', 'PedidoConfirmado', p_pedido,
      jsonb_build_object('pedido_id', r.id, 'cliente', r.cliente, 'destino', r.destino,
                         'total', r.total, 'vehiculo', p_vehiculo));
  ELSE
    PERFORM outbox_agregar('logiandes.eventos', 'pedido.cancelado', 'PedidoCancelado', p_pedido,
      jsonb_build_object('pedido_id', r.id, 'cliente', r.cliente, 'motivo', p_motivo,
                         'compensado', p_compensado));
  END IF;
END $$;

-- Orquestador: aplica una respuesta de un participante (credito o despacho) a la maquina de estados.
-- Lo llama el consumidor de q.saga-pedidos DESPUES de registrar el message_id (idempotencia).
-- Devuelve la transicion aplicada o 'ignorado' si la respuesta no corresponde al estado actual
-- (respuesta tardia o fuera de orden): la SAGA nunca retrocede.
CREATE OR REPLACE FUNCTION procesar(p_message uuid, p_tipo text, p_datos jsonb)
RETURNS text LANGUAGE plpgsql AS $$
DECLARE
  v_pedido bigint := (p_datos ->> 'pedido_id')::bigint;
  s saga_pedido%ROWTYPE;
  p pedidos%ROWTYPE;
BEGIN
  SELECT * INTO s FROM saga_pedido WHERE pedido_id = v_pedido FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'SAGA inexistente para el pedido %', v_pedido USING ERRCODE = 'P0002';
  END IF;
  SELECT * INTO p FROM pedidos WHERE id = v_pedido;

  IF p_tipo = 'CupoReservado' AND s.estado = 'PENDIENTE' THEN
    -- T2 completado -> T3: ordenar la asignacion de vehiculo.
    PERFORM saga_mover(v_pedido, s.estado, 'CUPO_RESERVADO', p_tipo, p_message);
    PERFORM outbox_agregar('logiandes.comandos', 'despacho.asignar-vehiculo', 'AsignarVehiculo', v_pedido,
      jsonb_build_object('pedido_id', v_pedido, 'destino', p.destino));
    RETURN 'PENDIENTE->CUPO_RESERVADO';

  ELSIF p_tipo = 'CupoRechazado' AND s.estado = 'PENDIENTE' THEN
    -- T2 fallo: no hay pasos previos que compensar; C1 cancela el pedido.
    PERFORM saga_mover(v_pedido, s.estado, 'CANCELADO', p_tipo, p_message, 'cupo de credito insuficiente');
    PERFORM pedido_finalizar(v_pedido, 'CANCELADO', 'cupo de credito insuficiente', NULL, false);
    RETURN 'PENDIENTE->CANCELADO';

  ELSIF p_tipo = 'VehiculoAsignado' AND s.estado = 'CUPO_RESERVADO' THEN
    -- T3 completado -> T4 (paso pivote): confirmar el pedido.
    PERFORM saga_mover(v_pedido, s.estado, 'CONFIRMADO', p_tipo, p_message, NULL, p_datos ->> 'vehiculo');
    PERFORM pedido_finalizar(v_pedido, 'CONFIRMADO', NULL, p_datos ->> 'vehiculo', false);
    RETURN 'CUPO_RESERVADO->CONFIRMADO';

  ELSIF p_tipo = 'VehiculoNoDisponible' AND s.estado = 'CUPO_RESERVADO' THEN
    -- T3 fallo: compensar en orden inverso. C2 = liberar el cupo reservado en T2.
    PERFORM saga_mover(v_pedido, s.estado, 'COMPENSANDO', p_tipo, p_message, p_datos ->> 'motivo');
    PERFORM outbox_agregar('logiandes.comandos', 'credito.liberar-cupo', 'LiberarCupo', v_pedido,
      jsonb_build_object('pedido_id', v_pedido, 'cliente', p.cliente, 'monto', p.total));
    RETURN 'CUPO_RESERVADO->COMPENSANDO';

  ELSIF p_tipo = 'CupoLiberado' AND s.estado = 'COMPENSANDO' THEN
    -- C2 completada -> C1: cancelar el pedido.
    PERFORM saga_mover(v_pedido, s.estado, 'CANCELADO', p_tipo, p_message);
    PERFORM pedido_finalizar(v_pedido, 'CANCELADO', s.motivo, NULL, true);
    RETURN 'COMPENSANDO->CANCELADO';
  END IF;

  INSERT INTO saga_transiciones (pedido_id, desde, hacia, evento, message_id)
  VALUES (v_pedido, s.estado, s.estado, p_tipo || ' (ignorado)', p_message);
  RETURN 'ignorado';
END $$;
