#!/usr/bin/env bash
# Rotacion de la clave del dominio "documentos":
#   1. Objeto escrito con clave-documentos (version 1 de la clave).
#   2. Se crea clave-documentos-2 y pasa a ser la clave por defecto del bucket.
#   3. Los objetos nuevos usan la clave nueva; los antiguos siguen legibles (su DEK sellada
#      con la clave anterior sigue pudiendo abrirse mientras esa clave exista).
#   4. (Opcional) Re-cifrado del objeto antiguo con la clave nueva (copia sobre si mismo).
set -euo pipefail
cd "$(dirname "$0")/.."
A=logiandes
SALIDA="evidencias/rotacion-$(date +%Y%m%d-%H%M%S).txt"
mkdir -p muestras evidencias
m() { scripts/mc.sh admin "$@" 2>&1 | tee -a "$SALIDA"; }
enc() { scripts/mc.sh admin stat "$A/documentos/$1" | grep -iE 'Name|Encrypt|Version' | tee -a "$SALIDA"; }
for g in guia-0000 guia-0001; do printf '%%PDF-1.4\n%% %s guia de remision (prueba)\n' "$g" > "muestras/$g.pdf"; done

echo "== 1. Antes de rotar: objeto con clave-documentos" | tee -a "$SALIDA"
m encrypt info "$A/documentos"
m cp /muestras/guia-0000.pdf "$A/documentos/guia-0000.pdf"; enc guia-0000.pdf

echo "== 2. Clave nueva y cambio de la clave por defecto del bucket" | tee -a "$SALIDA"
m admin kms key create "$A" clave-documentos-2
m encrypt set sse-kms clave-documentos-2 "$A/documentos"
m encrypt info "$A/documentos"

echo "== 3. Objeto nuevo con la clave nueva; el antiguo sigue legible" | tee -a "$SALIDA"
m cp /muestras/guia-0001.pdf "$A/documentos/guia-0001.pdf"; enc guia-0001.pdf
enc guia-0000.pdf
scripts/mc.sh svc-documentos cat "$A/documentos/guia-0000.pdf" | head -n2 | tee -a "$SALIDA"

echo "== 4. (Opcional) Re-cifrado del objeto antiguo con la clave nueva" | tee -a "$SALIDA"
m cp --enc-kms "$A/documentos/guia-0000.pdf=clave-documentos-2" \
  "$A/documentos/guia-0000.pdf" "$A/documentos/guia-0000.pdf"
enc guia-0000.pdf
m ls --versions "$A/documentos/guia-0000.pdf"
echo "Nota: con versionado, la version anterior sigue cifrada con clave-documentos; por eso" | tee -a "$SALIDA"
echo "la clave antigua se RETIRA (no genera DEK nuevas) pero no se DESTRUYE (scripts/retirar-clave.sh)." | tee -a "$SALIDA"
