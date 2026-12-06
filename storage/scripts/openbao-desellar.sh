#!/usr/bin/env bash
# Procedimiento de desellado (despues de cada reinicio de OpenBao).
# Dos custodios ingresan, cada uno, su fragmento de la clave de desellado (no se muestran).
set -euo pipefail
cd "$(dirname "$0")/.."
DC=(docker compose -f compose/docker-compose.yml)
"${DC[@]}" exec -T openbao bao status || true
for n in 1 2; do
  read -rsp "Fragmento de desellado del custodio $n: " FRAG; echo
  "${DC[@]}" exec -T openbao bao operator unseal "$FRAG" | grep -E 'Sealed|Unseal Progress'
done
unset FRAG
"${DC[@]}" exec -T openbao bao status
