-- Tarea 5: una base y un rol por servicio en el cluster PostgreSQL de la Tarea 3 (base por servicio).
-- Se ejecuta UNA vez en el primario, como postgres, con las contrasenas como variables de psql:
--   psql -v p_pedidos=... -v p_credito=... -v p_despacho=... -v p_rastreo=... \
--        -v p_facturacion=... -v p_notificaciones=... -f 00-roles-bases.sql
-- pg_hba (Patroni) solo deja entrar a cada rol svc_X a la base del mismo nombre ("sameuser").
\set ON_ERROR_STOP on

SELECT format('CREATE ROLE %I LOGIN PASSWORD %L CONNECTION LIMIT 30', r.rol, r.clave)
FROM (VALUES ('svc_pedidos', :'p_pedidos'), ('svc_credito', :'p_credito'),
             ('svc_despacho', :'p_despacho'), ('svc_rastreo', :'p_rastreo'),
             ('svc_facturacion', :'p_facturacion'), ('svc_notificaciones', :'p_notificaciones')) AS r(rol, clave)
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r.rol)
\gexec

-- Si el rol ya existia (segunda ejecucion), se actualiza su contrasena.
SELECT format('ALTER ROLE %I PASSWORD %L', r.rol, r.clave)
FROM (VALUES ('svc_pedidos', :'p_pedidos'), ('svc_credito', :'p_credito'),
             ('svc_despacho', :'p_despacho'), ('svc_rastreo', :'p_rastreo'),
             ('svc_facturacion', :'p_facturacion'), ('svc_notificaciones', :'p_notificaciones')) AS r(rol, clave)
\gexec

SELECT format('CREATE DATABASE %I OWNER %I', b, b)
FROM unnest(ARRAY['svc_pedidos', 'svc_credito', 'svc_despacho', 'svc_rastreo',
                  'svc_facturacion', 'svc_notificaciones']) AS b
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = b)
\gexec

-- Nadie mas puede conectarse a la base de un servicio.
SELECT format('REVOKE ALL ON DATABASE %I FROM PUBLIC', b)
FROM unnest(ARRAY['svc_pedidos', 'svc_credito', 'svc_despacho', 'svc_rastreo',
                  'svc_facturacion', 'svc_notificaciones']) AS b
\gexec
