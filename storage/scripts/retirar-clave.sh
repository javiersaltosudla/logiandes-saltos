#!/usr/bin/env bash
# Retiro de una clave despues de la rotacion: KES deja de GENERAR claves de datos con ella,
# pero sigue permitiendo DESCIFRAR (las versiones antiguas de los objetos la necesitan).
# El cambio queda en kes/config.yml (registro en Git del estado de la politica).
# Uso: scripts/retirar-clave.sh clave-documentos
set -euo pipefail
cd "$(dirname "$0")/.."
CLAVE="${1:?Indique la clave a retirar, p. ej. clave-documentos}"
DC=(docker compose -f compose/docker-compose.yml)
A=logiandes
REGLA="/v1/key/generate/${CLAVE}"
if ! grep -qF -- "- ${REGLA}" kes/config.yml; then
  if grep -q '^    deny: \[\]' kes/config.yml; then
    sed -i "s#^    deny: \[\]#    deny:\n      - ${REGLA}#" kes/config.yml
  else
    sed -i "/^    deny:/a\\      - ${REGLA}" kes/config.yml
  fi
fi
grep -A3 '^    deny:' kes/config.yml
"${DC[@]}" up -d --force-recreate kes; sleep 5
echo "== Escribir con la clave retirada (se espera error):"
printf 'prueba retiro\n' > muestras/retiro.txt
scripts/mc.sh admin cp --enc-kms "$A/documentos/retiro.txt=${CLAVE}" /muestras/retiro.txt "$A/documentos/retiro.txt" \
  && echo "INESPERADO: se pudo cifrar con ${CLAVE}" || echo "OK: KES rechaza generar DEK con ${CLAVE}"
echo "== Leer una version antigua cifrada con la clave retirada (se espera exito):"
VID=$(scripts/mc.sh admin ls --versions --json "$A/documentos/guia-0000.pdf" | jq -r '.versionId' | tail -n1)
scripts/mc.sh admin stat --version-id "$VID" "$A/documentos/guia-0000.pdf" | grep -iE 'Encrypt|Version'
scripts/mc.sh admin cat --version-id "$VID" "$A/documentos/guia-0000.pdf" | head -n2
