-- Esquema de prueba de LogiAndes (Tarea 3). Se ejecuta UNA vez en el primario, como postgres:
--   sudo -u postgres psql -v app_password="$APP_PASSWORD" -f esquema.sql
-- La contrasena llega como variable de psql y no queda escrita en el repositorio.
\set ON_ERROR_STOP on

CREATE ROLE logiandes_app LOGIN PASSWORD :'app_password';
CREATE DATABASE logiandes OWNER logiandes_app;

\connect logiandes
SET ROLE logiandes_app;

-- Tabla del experimento de conmutacion, tomada de la Guia de laboratorio 3 (enunciado) con la
-- columna "experimento" agregada para conservar las seis pruebas en la misma base.
-- "creado" usa clock_timestamp() para registrar la hora real de cada escritura.
CREATE TABLE prueba_failover (
  experimento text        NOT NULL,
  id          bigint      NOT NULL,
  creado      timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (experimento, id)
);

-- Tabla de negocio para la prueba de borrado accidental y restauracion PITR.
CREATE TABLE pedidos (
  id      bigint        PRIMARY KEY,
  cliente text          NOT NULL,
  estado  text          NOT NULL,
  total   numeric(10,2) NOT NULL,
  creado  timestamptz   NOT NULL
);

-- 20 000 pedidos deterministas: el mismo contenido en cualquier ejecucion.
INSERT INTO pedidos (id, cliente, estado, total, creado)
SELECT g,
       'CLI-' || lpad((g % 500)::text, 4, '0'),
       (ARRAY['CREADO', 'EN_RUTA', 'ENTREGADO', 'DEVUELTO'])[1 + g % 4],
       round((10 + (g * 37) % 990)::numeric + (g % 100) / 100.0, 2),
       timestamptz '2026-01-01 00:00:00+00' + make_interval(mins => g)
FROM generate_series(1, 20000) AS g;

ANALYZE pedidos;
