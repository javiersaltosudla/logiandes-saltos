#!/usr/bin/env bash
# Crea las seis bases de servicio (una por servicio, con su rol) y sus esquemas en el primario
# del cluster PostgreSQL de la Tarea 3. Se ejecuta en WSL, desde la raiz del repositorio, con
# ~/.logiandes-servicios.env cargado. Es idempotente.
set -euo pipefail
: "${PG_PASS_PEDIDOS:?Cargue primero: source ~/.logiandes-servicios.env}"
SQL="$(cd "$(dirname "$0")/.." && pwd)/sql"
L=$(ssh logiandes-pg1 'pgctl list -f json' | jq -r '.[] | select(.Role=="Leader") | .Member')
echo "Primario actual: $L"
PSQL="sudo -u postgres psql -X -q -v ON_ERROR_STOP=1"

echo "== Roles y bases"
ssh "logiandes-$L" "$PSQL -v p_pedidos=$PG_PASS_PEDIDOS -v p_credito=$PG_PASS_CREDITO -v p_despacho=$PG_PASS_DESPACHO \
  -v p_rastreo=$PG_PASS_RASTREO -v p_facturacion=$PG_PASS_FACTURACION -v p_notificaciones=$PG_PASS_NOTIFICACIONES -f -" \
  < "$SQL/00-roles-bases.sql"

esquema() {  # esquema <servicio> <archivos...>: los objetos quedan a nombre del rol del servicio
  local s=$1; shift
  { echo "SET ROLE svc_$s;"; for f in "$@"; do cat "$SQL/$f"; done; } \
    | ssh "logiandes-$L" "$PSQL -d svc_$s -f -" 2>&1 | grep -v 'already exists, skipping' || true
  echo "   svc_$s: $(ssh "logiandes-$L" "sudo -u postgres psql -XAtd svc_$s -c \"SELECT string_agg(tablename, ', ' ORDER BY tablename) FROM pg_tables WHERE schemaname='public'\"")"
}
echo "== Esquemas"
esquema pedidos        01-inbox.sql 02-outbox.sql 10-pedidos.sql
esquema credito        01-inbox.sql 02-outbox.sql 20-credito.sql
esquema despacho       01-inbox.sql 02-outbox.sql 30-despacho.sql
esquema rastreo        01-inbox.sql 40-rastreo.sql
esquema facturacion    01-inbox.sql 50-facturacion.sql
esquema notificaciones 01-inbox.sql 60-notificaciones.sql
