#!/usr/bin/env bash
# Inicializa OpenBao (una sola vez) y lo desella.
# - Shamir: 3 fragmentos de la clave de desellado, se necesitan 2 (umbral).
# - El resultado (fragmentos + token raiz) queda en ~/openbao-init.json con permisos 600.
#   Copielo a WSL y a su gestor de contrasenas y luego BORRELO de la VM:
#   los fragmentos no deben vivir en el mismo servidor que protegen.
set -euo pipefail
cd "$(dirname "$0")/.."
DC=(docker compose -f compose/docker-compose.yml)
"${DC[@]}" up -d openbao
for _ in $(seq 1 30); do
  rc=0; "${DC[@]}" exec -T openbao bao status >/dev/null 2>&1 || rc=$?
  if [ "$rc" -eq 0 ] || [ "$rc" -eq 2 ]; then break; fi   # 0 = desellado, 2 = sellado (ya responde)
  sleep 2
done
if "${DC[@]}" exec -T openbao bao status -format=json | jq -e '.initialized' >/dev/null; then
  echo "OpenBao ya estaba inicializado."; exit 0
fi
umask 077
"${DC[@]}" exec -T openbao bao operator init -key-shares=3 -key-threshold=2 -format=json > ~/openbao-init.json
for i in 0 1; do
  "${DC[@]}" exec -T openbao bao operator unseal "$(jq -r ".unseal_keys_b64[$i]" ~/openbao-init.json)" >/dev/null
done
"${DC[@]}" exec -T openbao bao status
echo "Fragmentos y token raiz en ~/openbao-init.json (permisos 600). Copielos a WSL y borre el archivo de la VM."
