-- Participante T3: asignacion de vehiculos por cobertura (base svc_despacho).
CREATE TABLE IF NOT EXISTS destinos (
  destino text PRIMARY KEY,
  zona    text NOT NULL
);
CREATE TABLE IF NOT EXISTS vehiculos (
  id        text PRIMARY KEY,
  zona      text NOT NULL,
  asignados int  NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS asignaciones (
  pedido_id   bigint      PRIMARY KEY,
  vehiculo    text        NOT NULL REFERENCES vehiculos (id),
  destino     text        NOT NULL,
  asignado_en timestamptz NOT NULL DEFAULT clock_timestamp()
);

-- Cobertura de la flota: Galapagos NO tiene cobertura (provoca VehiculoNoDisponible y compensacion).
INSERT INTO destinos VALUES ('Quito', 'Sierra'), ('Ambato', 'Sierra'), ('Cuenca', 'Austro'),
  ('Loja', 'Austro'), ('Guayaquil', 'Costa'), ('Manta', 'Costa')
ON CONFLICT DO NOTHING;
INSERT INTO vehiculos (id, zona)
SELECT 'VH-' || z.prefijo || '-' || lpad(g::text, 2, '0'), z.zona
FROM (VALUES ('SIE', 'Sierra'), ('AUS', 'Austro'), ('COS', 'Costa')) AS z(prefijo, zona),
     generate_series(1, 4) AS g
ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION procesar(p_message uuid, p_tipo text, p_datos jsonb)
RETURNS text LANGUAGE plpgsql AS $$
DECLARE
  v_pedido  bigint := (p_datos ->> 'pedido_id')::bigint;
  v_destino text   := p_datos ->> 'destino';
  v_zona    text;
  v_vh      text;
BEGIN
  IF p_tipo <> 'AsignarVehiculo' THEN
    RAISE EXCEPTION 'Tipo de mensaje no soportado por despacho: %', p_tipo USING ERRCODE = '22023';
  END IF;

  SELECT vehiculo INTO v_vh FROM asignaciones WHERE pedido_id = v_pedido;
  IF NOT FOUND THEN
    SELECT zona INTO v_zona FROM destinos WHERE destino = v_destino;
    IF v_zona IS NOT NULL THEN
      -- Vehiculo de la zona con menos asignaciones (reparto de carga).
      SELECT id INTO v_vh FROM vehiculos WHERE zona = v_zona ORDER BY asignados, id LIMIT 1 FOR UPDATE;
      UPDATE vehiculos SET asignados = asignados + 1 WHERE id = v_vh;
      INSERT INTO asignaciones (pedido_id, vehiculo, destino) VALUES (v_pedido, v_vh, v_destino);
    END IF;
  END IF;

  IF v_vh IS NOT NULL THEN
    PERFORM outbox_agregar('logiandes.eventos', 'despacho.vehiculo-asignado', 'VehiculoAsignado', v_pedido,
      jsonb_build_object('pedido_id', v_pedido, 'vehiculo', v_vh, 'destino', v_destino));
    RETURN 'VehiculoAsignado';
  END IF;
  -- La transaccion local no reservo nada: no hay vehiculo que liberar (C3 no aplica).
  PERFORM outbox_agregar('logiandes.eventos', 'despacho.vehiculo-no-disponible', 'VehiculoNoDisponible', v_pedido,
    jsonb_build_object('pedido_id', v_pedido, 'destino', v_destino, 'motivo', 'sin cobertura en ' || v_destino));
  RETURN 'VehiculoNoDisponible';
END $$;
