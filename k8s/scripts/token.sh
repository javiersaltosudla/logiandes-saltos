#!/usr/bin/env bash
# Pide un access token con credenciales de cliente y muestra sus afirmaciones (claims).
# Uso:  k8s/scripts/token.sh integracion-farmasur | integracion-auditoria
set -euo pipefail
source "$(dirname "$0")/comun.sh"
cliente="${1:-integracion-farmasur}"
t=$(token "$cliente")
[ -n "$t" ] && [ "$t" != null ] || { echo "No se obtuvo token (Keycloak arrancando o secreto incorrecto)"; exit 1; }
echo "Token de $cliente: ${t:0:24}... (${#t} caracteres; no se muestra completo)"
claims "$t" | jq '{iss, aud, azp, sub, exp, iat, vida_s: (.exp - .iat), roles: .realm_access.roles}'
