#!/usr/bin/env bash
# Demuestra la dependencia del cifrado respecto de OpenBao y el procedimiento de desellado:
#   1. Lectura normal de un objeto cifrado.
#   2. Reinicio de OpenBao (queda SELLADO) y de KES (pierde su cache de claves).
#   3. La lectura falla: nadie puede abrir la DEK del objeto sin la clave raiz del dominio.
#   4. Dos custodios desellan OpenBao (scripts/openbao-desellar.sh); KES se reconecta.
#   5. La lectura vuelve a funcionar.
set -uo pipefail
cd "$(dirname "$0")/.."
DC=(docker compose -f compose/docker-compose.yml)
A=logiandes
OBJ="$A/documentos/guia-0001.pdf"
hora() { date -u +%T; }
leer() { if scripts/mc.sh auditoria cat "$OBJ" >/dev/null 2>&1; then echo "[$(hora)] lectura de $OBJ: EXITO"; else echo "[$(hora)] lectura de $OBJ: FALLA"; fi; }

echo "== 1. Estado inicial"; leer
echo "== 2. Reinicio de OpenBao y KES"
"${DC[@]}" restart openbao kes; sleep 8
"${DC[@]}" exec -T openbao bao status | grep -E 'Sealed|Unseal Progress'
echo "== 3. Lectura con OpenBao sellado"; leer
echo "== 4. Desellado por dos custodios"
scripts/openbao-desellar.sh
"${DC[@]}" restart kes; sleep 5
echo "== 5. Lectura despues del desellado"; leer
