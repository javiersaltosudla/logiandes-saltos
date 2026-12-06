#!/usr/bin/env bash
# Crea las politicas IAM (politicas/*.json) y una cuenta por servicio con su politica.
# Principio de minimo privilegio: cada cuenta ve solo su bucket y solo las acciones que usa.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source secretos/servicios.env
mc() { scripts/mc.sh admin "$@"; }
A=logiandes
declare -A SECRETO=(
  [svc-pgbackrest]="$SVC_PGBACKREST_SECRET"
  [svc-pgbackrest-expire]="$SVC_PGBACKREST_EXPIRE_SECRET"
  [svc-pgrestore]="$SVC_PGRESTORE_SECRET"
  [svc-documentos]="$SVC_DOCUMENTOS_SECRET"
  [svc-evidencias]="$SVC_EVIDENCIAS_SECRET"
  [auditoria]="$AUDITORIA_SECRET"
)
for cuenta in "${!SECRETO[@]}"; do
  mc admin policy create "$A" "$cuenta" "/politicas/${cuenta}.json"
  mc admin user add "$A" "$cuenta" "${SECRETO[$cuenta]}" >/dev/null
  mc admin policy attach "$A" "$cuenta" --user "$cuenta" || true
  echo "Cuenta $cuenta creada con la politica $cuenta"
done
echo "== Cuentas y politicas"
mc admin user list "$A"
