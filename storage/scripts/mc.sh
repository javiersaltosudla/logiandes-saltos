#!/usr/bin/env bash
# Ejecuta el cliente mcli (pgsty/mc) contra el cluster con las credenciales de una cuenta.
# Uso: scripts/mc.sh <cuenta> <argumentos de mc>   (alias del cluster: "logiandes")
#   cuenta: admin | svc-pgbackrest | svc-pgbackrest-expire | svc-pgrestore |
#           svc-documentos | svc-evidencias | auditoria
# Las credenciales viajan como variable de entorno del contenedor (MC_HOST_logiandes) y no se
# escriben en disco. TLS: el contenedor confia en la CA de laboratorio.
set -euo pipefail
cd "$(dirname "$0")/.."
CUENTA="$1"; shift
# shellcheck disable=SC1091
source compose/.env
# shellcheck disable=SC1091
source secretos/servicios.env
case "$CUENTA" in
  admin)                 AK="$MINIO_ROOT_USER"; SK="$MINIO_ROOT_PASSWORD" ;;
  svc-pgbackrest)        AK="$CUENTA"; SK="$SVC_PGBACKREST_SECRET" ;;
  svc-pgbackrest-expire) AK="$CUENTA"; SK="$SVC_PGBACKREST_EXPIRE_SECRET" ;;
  svc-pgrestore)         AK="$CUENTA"; SK="$SVC_PGRESTORE_SECRET" ;;
  svc-documentos)        AK="$CUENTA"; SK="$SVC_DOCUMENTOS_SECRET" ;;
  svc-evidencias)        AK="$CUENTA"; SK="$SVC_EVIDENCIAS_SECRET" ;;
  auditoria)             AK="$CUENTA"; SK="$AUDITORIA_SECRET" ;;
  *) echo "Cuenta desconocida: $CUENTA"; exit 2 ;;
esac
export MC_HOST_logiandes="https://${AK}:${SK}@s3.datos.logiandes.local:9000"
exec docker compose -f compose/docker-compose.yml --profile herramientas run --rm -T \
  -e MC_HOST_logiandes mc "$@"
