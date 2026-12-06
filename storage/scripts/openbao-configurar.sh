#!/usr/bin/env bash
# Configura OpenBao para KES (una sola vez, con el token raiz):
#   - motor K/V v2 en kv/ (KES guarda las claves raiz de cada dominio en kv/kes/<clave>)
#   - politica "kes" que solo permite kv/kes/*
#   - AppRole "kes" (credencial de maquina de KES) y su role_id / secret_id en compose/.env
# El registro de auditoria (/openbao/logs/audit.log) se declara en openbao/openbao.hcl:
# OpenBao no permite crearlo por la API.
set -euo pipefail
cd "$(dirname "$0")/.."
DC=(docker compose -f compose/docker-compose.yml)
read -rsp "Token raiz de OpenBao: " BAO_TOKEN; echo
b() { "${DC[@]}" exec -T -e BAO_TOKEN="$BAO_TOKEN" openbao bao "$@"; }

b secrets enable -path=kv -version=2 kv
b policy write kes /openbao/politicas/kes-politica.hcl
b auth enable approle
b write auth/approle/role/kes token_policies=kes token_ttl=1h token_max_ttl=4h \
  secret_id_num_uses=0 token_num_uses=0
ROLE_ID=$(b read -field=role_id auth/approle/role/kes/role-id)
SECRET_ID=$(b write -f -field=secret_id auth/approle/role/kes/secret-id)

sed -i -e "s#^BAO_APPROLE_ID=.*#BAO_APPROLE_ID=${ROLE_ID}#" \
       -e "s#^BAO_APPROLE_SECRET=.*#BAO_APPROLE_SECRET=${SECRET_ID}#" compose/.env
echo "== Motores de secretos, metodos de autenticacion y auditoria"
b secrets list; b auth list; b audit list
b read auth/approle/role/kes
unset BAO_TOKEN SECRET_ID
echo "AppRole 'kes' creado; role_id y secret_id guardados en compose/.env (permisos 600)."
