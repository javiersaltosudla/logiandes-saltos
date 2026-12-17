#!/usr/bin/env bash
# Tarea 7: capacidad libre del cluster, replicas de pedidos-api que caben y conexiones a PostgreSQL.
#   scaling/capacidad.sh        -> calculo con los requests actuales
#   scaling/capacidad.sh --db   -> ademas, conexiones REALES a PostgreSQL por usuario (en el primario)
set -euo pipefail
source "$(dirname "$0")/../k8s/scripts/comun.sh"
T=$(mktemp -d)
kubectl get nodes -o json > "$T/n.json"; kubectl get pods -A -o json > "$T/p.json"
python3 "$RAIZ/scaling/capacidad.py" "$T/n.json" "$T/p.json"
rm -rf "$T"
if [ "${1:-}" = "--db" ]; then
  for n in pg1 pg2 pg3; do
    if [ "$(ssh "logiandes-$n" "sudo -u postgres psql -Atc 'select pg_is_in_recovery()'" 2>/dev/null)" = "f" ]; then
      echo; echo "== Conexiones reales en el primario ($n), por usuario"
      ssh "logiandes-$n" "sudo -u postgres psql -c \"select usename, count(*) as conexiones from pg_stat_activity where backend_type='client backend' group by 1 order by 2 desc\""
      ssh "logiandes-$n" "sudo -u postgres psql -Atc \"select 'total=' || count(*) || ' de max_connections=' || current_setting('max_connections') from pg_stat_activity where backend_type='client backend'\""
      break
    fi
  done
fi
