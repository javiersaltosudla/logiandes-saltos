#!/bin/bash
# Prueba de restauracion desde el repo2 en el nodo aislado pgrestore (cuenta svc-pgrestore,
# solo lectura). Restaura el ultimo respaldo del repo2 hasta su punto consistente y lo promueve.
# Uso: sudo logiandes-restaurar-prueba-repo2.sh
set -euo pipefail
PGDATA=/var/lib/postgresql/16/patroni
BIN=/usr/lib/postgresql/16/bin
REG=/var/log/logiandes-restaurar-repo2.log
ahora() { date +%s.%N; }
iso() { date -u +%FT%T.%3NZ; }

t0=$(ahora)
echo "[$(iso)] Inicio de la restauracion desde repo2" | tee -a "$REG"
sudo -u postgres "$BIN/pg_ctl" -D "$PGDATA" stop -m fast >/dev/null 2>&1 || true
rm -rf "$PGDATA"; install -d -o postgres -g postgres -m 0700 "$PGDATA"
sudo -u postgres pgbackrest --stanza=logiandes --repo=2 --pg1-path="$PGDATA" \
  --type=immediate --target-action=promote --archive-mode=off \
  --log-level-console=info restore 2>&1 | tee -a "$REG"
t1=$(ahora)
sudo -u postgres "$BIN/pg_ctl" -D "$PGDATA" -l /var/log/postgresql/repo2.log -w -t 3600 \
  -o "-c listen_addresses=localhost -c synchronous_standby_names='' -c cluster_name=repo2" start
until [ "$(sudo -u postgres psql -h /var/run/postgresql -XAtc 'SELECT pg_is_in_recovery()' 2>/dev/null)" = "f" ]; do sleep 1; done
t2=$(ahora)
awk -v a="$t0" -v b="$t1" -v c="$t2" 'BEGIN {
  printf "Copia desde repo2 ........ %.1f s\nRecuperacion y promocion .. %.1f s\nTotal ..................... %.1f s\n", b-a, c-b, c-a
}' | tee -a "$REG"
# Control de integridad: mismo calculo que data/sql/control.sql (Control 1) en el primario.
sudo -u postgres psql -h /var/run/postgresql -d logiandes -XAtc \
  "SELECT 'pedidos=' || count(*) || ' suma=' || sum(total) || ' huella=' ||
          md5(string_agg(id || ':' || estado || ':' || total, ',' ORDER BY id)) FROM pedidos" | tee -a "$REG"
echo "[$(iso)] Restauracion desde repo2 terminada." | tee -a "$REG"
