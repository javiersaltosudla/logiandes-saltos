-- Tarea 6: datos de entrega escritos por el usuario (los inspecciona el WAF) y autor de cada pedido
-- (control de repudio: usuario|cliente OIDC|sub del JWT validado por la malla). Idempotente.
ALTER TABLE pedidos ADD COLUMN IF NOT EXISTS direccion     text;
ALTER TABLE pedidos ADD COLUMN IF NOT EXISTS observaciones text;
ALTER TABLE pedidos ADD COLUMN IF NOT EXISTS creado_por    text;
