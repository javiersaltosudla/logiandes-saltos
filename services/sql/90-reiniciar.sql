-- Deja la base del servicio en cero antes de la prueba final (se ejecuta como postgres en cada base).
-- Conserva los datos maestros (cupos, destinos, vehiculos) y reinicia sus contadores.
DO $$
DECLARE t text;
BEGIN
  FOR t IN SELECT tablename FROM pg_tables WHERE schemaname = 'public'
            AND tablename IN ('mensajes_procesados', 'duplicados', 'outbox', 'saga_transiciones', 'saga_pedido',
                              'pedidos', 'reservas', 'asignaciones', 'seguimiento', 'eventos_seguimiento',
                              'facturas', 'notificaciones')
  LOOP
    EXECUTE format('TRUNCATE %I RESTART IDENTITY CASCADE', t);
  END LOOP;
  IF to_regclass('cupos') IS NOT NULL THEN UPDATE cupos SET usado = 0; END IF;
  IF to_regclass('vehiculos') IS NOT NULL THEN UPDATE vehiculos SET asignados = 0; END IF;
  IF to_regclass('factura_secuencial') IS NOT NULL THEN PERFORM setval('factura_secuencial', 1, false); END IF;
END $$;
