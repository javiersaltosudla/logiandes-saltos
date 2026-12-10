-- Idempotencia del consumidor (patron inbox). Se aplica en TODAS las bases de servicio.
-- El consumidor inserta el message_id en la MISMA transaccion que su efecto de negocio:
--   INSERT ... ON CONFLICT DO NOTHING  -> 1 fila: mensaje nuevo, se aplica el efecto
--                                      -> 0 filas: duplicado, se registra y no se repite el efecto
CREATE TABLE IF NOT EXISTS mensajes_procesados (
  message_id   uuid        PRIMARY KEY,
  tipo         text        NOT NULL,
  cola         text        NOT NULL,
  procesado_en timestamptz NOT NULL DEFAULT clock_timestamp()
);

-- Entregas repetidas que se descartaron (evidencia de la idempotencia en la prueba de fallas).
CREATE TABLE IF NOT EXISTS duplicados (
  id          bigserial   PRIMARY KEY,
  message_id  uuid        NOT NULL,
  tipo        text        NOT NULL,
  redelivered boolean     NOT NULL,
  recibido_en timestamptz NOT NULL DEFAULT clock_timestamp()
);
