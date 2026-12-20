#!/usr/bin/env bash
# Proyecto Final, Componente 5: latencia de la capa de datos desde PostgreSQL (pg_stat_statements).
# Complementa el p95 medido en las trazas (spans CLIENT de los servicios): aqui se ve el tiempo DENTRO
# del servidor de cada consulta principal (llamadas, media, desviacion y maximo) y la proporcion de
# lecturas servidas desde memoria. pg_stat_statements no calcula percentiles: el p95 sale de las trazas.
# Uso (WSL, raiz del repositorio):
#   data/scripts/latencia-consultas.sh reiniciar          # pone en cero las estadisticas antes de la prueba
#   data/scripts/latencia-consultas.sh [salida.txt]       # informe despues de la prueba
set -euo pipefail
L=""
for n in pg1 pg2 pg3; do
  L=$(ssh -o ConnectTimeout=5 "logiandes-$n" "sudo -u postgres patronictl -c /etc/patroni/patroni.yml list -f json" 2>/dev/null \
      | python3 -c 'import sys, json; print(next((m["Member"] for m in json.load(sys.stdin) if m.get("Role") == "Leader"), ""))') || true
  [ -n "$L" ] && break
done
[ -n "$L" ] || { echo "No se encontro el primario."; exit 1; }
PSQL="sudo -u postgres psql -X -q -v ON_ERROR_STOP=1 -d postgres"
ssh "logiandes-$L" "$PSQL -c 'CREATE EXTENSION IF NOT EXISTS pg_stat_statements'"
if [ "${1:-}" = reiniciar ]; then
  ssh "logiandes-$L" "$PSQL -c 'SELECT pg_stat_statements_reset()'" >/dev/null
  echo "Estadisticas de pg_stat_statements reiniciadas en $L ($(date -u +%FT%TZ))."; exit 0
fi
SALIDA="${1:-/dev/stdout}"
{
  echo "== Primario: $L  ($(date -u +%FT%TZ))"
  echo "== Consultas principales de los servicios (tiempo dentro del servidor, en ms)"
  ssh "logiandes-$L" "$PSQL -P pager=off" <<'SQL'
SELECT d.datname AS base,
       left(regexp_replace(s.query, '\s+', ' ', 'g'), 60) AS consulta,
       s.calls AS llamadas,
       round(s.mean_exec_time::numeric, 2) AS media_ms,
       round(s.stddev_exec_time::numeric, 2) AS desv_ms,
       round(s.max_exec_time::numeric, 1) AS max_ms,
       round(100.0 * s.shared_blks_hit / nullif(s.shared_blks_hit + s.shared_blks_read, 0), 1) AS pct_memoria
FROM pg_stat_statements s JOIN pg_database d ON d.oid = s.dbid
WHERE d.datname LIKE 'svc_%' AND s.calls > 100
ORDER BY s.total_exec_time DESC
LIMIT 12;
SQL
} | tee "$SALIDA"
