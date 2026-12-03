-- Consultas de control para verificar los datos antes del error y despues de la restauracion PITR.
-- Uso: psql ... -f control.sql   (en la base logiandes)
\pset footer off
\echo '--- Control 1: cantidad, suma y huella de la tabla pedidos'
SELECT count(*)                                                        AS pedidos,
       sum(total)                                                      AS suma_total,
       md5(string_agg(id || ':' || estado || ':' || total, ',' ORDER BY id)) AS huella
FROM pedidos;

\echo '--- Control 2: pedidos por estado'
SELECT estado, count(*) AS pedidos FROM pedidos GROUP BY estado ORDER BY estado;

\echo '--- Control 3: ultima escritura del generador de carga'
SELECT experimento, max(id) AS ultimo_id, max(creado) AS ultima_escritura
FROM prueba_failover GROUP BY experimento ORDER BY max(creado) DESC LIMIT 3;
