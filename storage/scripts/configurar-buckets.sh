#!/usr/bin/env bash
# Crea las claves por dominio en KES (guardadas en OpenBao), los buckets, el versionado,
# el cifrado SSE-KMS por defecto de cada bucket, las cuotas y la regla de ciclo de vida.
# Requiere: OpenBao desellado, KES y los cuatro nodos en marcha (docker compose ps).
set -euo pipefail
cd "$(dirname "$0")/.."
mc() { scripts/mc.sh admin "$@"; }
A=logiandes

echo "== 1. Claves por dominio (KEK en OpenBao, gestionadas por KES)"
for k in clave-documentos clave-evidencias clave-respaldos; do
  mc admin kms key create "$A" "$k" || echo "   ($k ya existia)"
done
mc admin kms key list "$A" || true

echo "== 2. Buckets (documentos y pg-backups con versionado)"
mc mb --ignore-existing --with-versioning "$A/documentos"
mc mb --ignore-existing --with-versioning "$A/pg-backups"
mc mb --ignore-existing "$A/evidencias"

echo "== 3. Cifrado por defecto SSE-KMS con la clave de cada dominio"
mc encrypt set sse-kms clave-documentos "$A/documentos"
mc encrypt set sse-kms clave-evidencias "$A/evidencias"
mc encrypt set sse-kms clave-respaldos  "$A/pg-backups"

echo "== 4. Cuotas (laboratorio: capacidad util aprox. 16 GiB con EC:2)"
mc quota set "$A/pg-backups" --size 8GiB
mc quota set "$A/documentos" --size 4GiB
mc quota set "$A/evidencias" --size 4GiB

echo "== 5. Ciclo de vida de pg-backups: versiones no actuales se eliminan a los 7 dias"
mc ilm rule add --noncurrent-expire-days 7 "$A/pg-backups"

echo "== Resumen"
for b in documentos evidencias pg-backups; do
  echo "--- $b"; mc version info "$A/$b"; mc encrypt info "$A/$b"; mc quota info "$A/$b"
done
mc ilm rule ls "$A/pg-backups"
