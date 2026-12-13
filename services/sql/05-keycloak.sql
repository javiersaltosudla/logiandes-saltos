-- Tarea 6: base y rol propios de Keycloak en el cluster PostgreSQL de la Tarea 3.
-- Se ejecuta como postgres en el primario:  psql -v p_keycloak=... -f 05-keycloak.sql
-- pg_hba ("sameuser") solo deja entrar al rol keycloak a la base keycloak, a traves del HAProxy.
\set ON_ERROR_STOP on
SELECT format('CREATE ROLE keycloak LOGIN PASSWORD %L CONNECTION LIMIT 40', :'p_keycloak')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'keycloak')
\gexec
SELECT format('ALTER ROLE keycloak PASSWORD %L', :'p_keycloak')
\gexec
SELECT 'CREATE DATABASE keycloak OWNER keycloak'
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'keycloak')
\gexec
REVOKE ALL ON DATABASE keycloak FROM PUBLIC;
