#!/bin/bash
# Restauracion a un punto en el tiempo (PITR) en el nodo aislado pgrestore.
# Uso: sudo logiandes-restaurar-pitr.sh "2026-12-05 15:04:31.123+00"
# - Restaura el ultimo respaldo anterior al objetivo y reproduce el WAL hasta esa hora.
# - archive-mode=off: el servidor restaurado no escribe en el repositorio de produccion.
# - El nodo no pertenece al cluster de Patroni ni esta detras del HAProxy, y su rol IAM solo
#   permite LEER el repositorio (entorno aislado por red y por permisos).
set -euo pipefail
if [ $# -ne 1 ]; then echo "Uso: $0 \"AAAA-MM-DD HH:MM:SS.mmm+00\""; exit 1; fi
OBJETIVO="$1"
PGDATA=/var/lib/postgresql/16/patroni
BIN=/usr/lib/postgresql/16/bin
REG=/var/log/logiandes-pitr.log
ahora() { date +%s.%N; }
iso() { date -u +%FT%T.%3NZ; }

t_inicio=$(ahora)
echo "[$(iso)] Inicio de la restauracion. Objetivo: ${OBJETIVO}" | tee -a "$REG"

sudo -u postgres "$BIN/pg_ctl" -D "$PGDATA" stop -m fast >/dev/null 2>&1 || true
rm -rf "$PGDATA"
install -d -o postgres -g postgres -m 0700 "$PGDATA"

sudo -u postgres pgbackrest --stanza=logiandes --pg1-path="$PGDATA" \
  --type=time --target="${OBJETIVO}" --target-action=promote --archive-mode=off \
  --log-level-console=info restore 2>&1 | tee -a "$REG"
t_copia=$(ahora)
echo "[$(iso)] Copia del respaldo terminada; se inicia PostgreSQL para reproducir el WAL." | tee -a "$REG"

sudo -u postgres "$BIN/pg_ctl" -D "$PGDATA" -l /var/log/postgresql/pitr.log -w -t 3600 \
  -o "-c listen_addresses=localhost -c synchronous_standby_names='' -c cluster_name=pitr" start

# La recuperacion termina cuando el servidor se promueve (target-action=promote).
until [ "$(sudo -u postgres psql -h /var/run/postgresql -XAtc 'SELECT pg_is_in_recovery()' 2>/dev/null)" = "f" ]; do
  sleep 1
done
t_fin=$(ahora)

awk -v a="$t_inicio" -v b="$t_copia" -v c="$t_fin" 'BEGIN {
  printf "Duracion de la copia del respaldo ........ %.1f s\n", b - a
  printf "Duracion de la reproduccion del WAL ...... %.1f s\n", c - b
  printf "Tiempo total de restauracion (RTO PITR) .. %.1f s\n", c - a
}' | tee -a "$REG"
echo "[$(iso)] Restauracion terminada. Ejecute las consultas de control (data/sql/control.sql)." | tee -a "$REG"
