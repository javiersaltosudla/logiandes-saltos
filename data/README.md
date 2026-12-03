# Capa de datos de LogiAndes (Tarea 3)

Ruta A: PostgreSQL 16 con Patroni 4 y etcd en tres VM de las subredes de datos, HAProxy como
punto de acceso y pgBackRest con archivado continuo del WAL hacia S3, cifrado en el cliente.
La infraestructura se crea con el modulo `infra/modules/database` desde `infra/envs/dev`.

| Carpeta | Contenido |
|---|---|
| `patroni/` | `patroni.yml.tftpl` (configuracion del cluster) y la unidad systemd de Patroni |
| `etcd/` | Unidad systemd de etcd (un miembro por nodo) |
| `pgbackrest/` | `pgbackrest.conf.tftpl` (sin secretos) y la programacion de respaldos (cron) |
| `haproxy/` | `haproxy.cfg.tftpl`: 5432 lectura-escritura y 5433 solo lectura |
| `scripts/` | Bootstrap de los nodos, generador de carga, analisis, caida del primario, PITR, TLS y grafico |
| `sql/` | Esquema de prueba y consultas de control |
| `evidencias/` | Salidas de los experimentos (registros, resumenes y graficos) |

## Puntos de acceso

| Uso | Destino | Quien puede conectarse |
|---|---|---|
| Lectura-escritura | `10.0.21.10:5432` (HAProxy -> lider de Patroni) | Subredes de aplicacion |
| Solo lectura | `10.0.21.10:5433` (HAProxy -> replicas) | Subredes de aplicacion |

## Secretos (fuera de Git)

Se cargan como variables de entorno desde `~/.logiandes-secretos.env` (fuera del repositorio):

```bash
export TF_VAR_pg_postgres_password=...     # openssl rand -hex 24
export TF_VAR_pg_replication_password=...
export TF_VAR_pg_restapi_password=...
export TF_VAR_pgbackrest_cipher_pass=...
export APP_PASSWORD=...                    # usuario logiandes_app (no lo usa OpenTofu)
```

Los certificados TLS de laboratorio se generan con `scripts/generar-tls.sh` en `data/tls/`
(excluida de Git).

## Conexion desde el nodo de aplicacion

```bash
export PGHOST=10.0.21.10 PGPORT=5432 PGDATABASE=logiandes PGUSER=logiandes_app
export PGSSLMODE=verify-ca PGSSLROOTCERT=$HOME/ca.crt PGPASSWORD=...   # APP_PASSWORD
python3 generador.py --experimento async-1
```

## Experimentos

1. `generador.py` en el nodo de aplicacion (carga continua).
2. `caida-primario.sh <experimento>` en WSL (SIGKILL a Patroni y PostgreSQL del lider; anota T0).
3. `analizar.py --experimento ... --modo ... --t0 ...` en el nodo de aplicacion (RTO, RPO, p95) y,
   como verificacion cruzada, la consulta de la Guia de laboratorio 3:
   `SELECT :ULTIMO_ACK - count(*) AS escrituras_perdidas FROM prueba_failover WHERE experimento = :'EXP' AND id <= :ULTIMO_ACK;`
4. `grafico.py` en WSL (escrituras por segundo alrededor de la caida).
5. `logiandes-restaurar-pitr.sh "<hora objetivo>"` en el nodo `pgrestore` (PITR aislada).
