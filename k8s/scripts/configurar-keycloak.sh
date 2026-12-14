#!/usr/bin/env bash
# Completa el realm logiandes despues de importarlo (Paso 3), con kcadm.sh dentro del pod de Keycloak:
#   1. contrasenas de los usuarios de prueba (cliente1, despachador1, auditor1);
#   2. lee los secretos que Keycloak genero para los clientes confidenciales y los guarda en
#      ~/.logiandes-servicios.env (KC_SECRET_FARMASUR, KC_SECRET_AUDITORIA);
#   3. deja en k8s/evidencias/03-keycloak-realm.txt el realm, los clientes, los flujos y los roles
#      (sin secretos).
# Las contrasenas viajan por la entrada estandar del pod, no como argumentos de comandos.
set -euo pipefail
source "$(dirname "$0")/comun.sh"
: "${KC_ADMIN_PASSWORD:?Cargue ~/.logiandes-servicios.env}"
ENVF="$HOME/.logiandes-servicios.env"
POD=$(kubectl -n identidad get pod -l app=keycloak -o jsonpath='{.items[0].metadata.name}')
KCADM=/opt/keycloak/bin/kcadm.sh
CFG="--config /tmp/kcadm.config"
kc() { kubectl -n identidad exec -i "$POD" -c keycloak -- "$@"; }

marca "Sesion de administracion (admin-temporal, realm master)"
printf '%s\n' "$KC_ADMIN_PASSWORD" | kc sh -c "read -r P; $KCADM config credentials $CFG --server http://localhost:8080 --realm master --user admin-temporal --password \"\$P\"" >/dev/null

marca "Contrasenas de los usuarios de prueba"
for par in cliente1:KC_PASS_CLIENTE1 despachador1:KC_PASS_DESPACHADOR1 auditor1:KC_PASS_AUDITOR1; do
  usuario=${par%%:*}; var=${par##*:}
  printf '%s\n' "${!var:?Falta $var}" | kc sh -c "read -r P; $KCADM set-password $CFG -r logiandes --username $usuario --new-password \"\$P\""
  echo "   $usuario: contrasena fijada"
done

marca "Secretos de los clientes confidenciales -> $ENVF"
for par in integracion-farmasur:KC_SECRET_FARMASUR integracion-auditoria:KC_SECRET_AUDITORIA; do
  cliente=${par%%:*}; var=${par##*:}
  id=$(kc $KCADM get clients $CFG -r logiandes -q clientId="$cliente" --fields id --format csv --noquotes | tr -d '\r')
  secreto=$(kc $KCADM get "clients/$id/client-secret" $CFG -r logiandes --fields value --format csv --noquotes | tr -d '\r')
  if grep -q "^export $var=" "$ENVF"; then sed -i "s|^export $var=.*|export $var=$secreto|" "$ENVF"
  else echo "export $var=$secreto" >> "$ENVF"; fi
  echo "   $cliente: secreto guardado en $var"
done

marca "Evidencia del realm (sin secretos) -> $EV/03-keycloak-realm.txt"
{
  echo "== Realm"
  kc $KCADM get realms/logiandes $CFG | jq '{realm, enabled, sslRequired, accessTokenLifespan, bruteForceProtected, failureFactor}'
  echo "== Clientes y flujos"
  kc $KCADM get clients $CFG -r logiandes | jq -r '.[] | select(.clientId | test("portal|integracion")) |
    [.clientId, (if .publicClient then "publico" else "confidencial" end),
     "codigo=\(.standardFlowEnabled)", "credenciales_cliente=\(.serviceAccountsEnabled)",
     "password_grant=\(.directAccessGrantsEnabled)", "implicito=\(.implicitFlowEnabled)",
     "pkce=\(.attributes["pkce.code.challenge.method"] // "-")",
     "vida_token=\(.attributes["access.token.lifespan"] // "realm")",
     "audiencia=\([.protocolMappers[]? | select(.protocolMapper=="oidc-audience-mapper") | .config["included.custom.audience"]] | join(","))"] | @tsv' | column -t
  echo "== Roles del realm"
  kc $KCADM get roles $CFG -r logiandes | jq -r '.[] | select(.name | test("cliente|despachador|auditor")) | [.name, .description] | @tsv' | column -t -s $'\t'
  echo "== Usuarios y sus roles"
  for u in cliente1 despachador1 auditor1 service-account-integracion-farmasur service-account-integracion-auditoria; do
    printf '%-40s %s\n' "$u" "$(kc $KCADM get-roles $CFG -r logiandes --uusername "$u" | jq -r '[.[].name | select(test("cliente|despachador|auditor"))] | join(",")')"
  done
} | tee "$EV/03-keycloak-realm.txt"
# Al final, porque cambia el emisor de los tokens del realm master (la sesion de kcadm deja de valer):
# la consola de administracion solo se usa por "kubectl port-forward ... 8081:8080" y el borde bloquea
# /realms/master; sin esto, la consola intenta su verificacion de cookies por el borde y no carga.
marca "Realm master (solo administracion): URL publica = http://localhost:8081 (port-forward)"
kc $KCADM update realms/master $CFG -s attributes.frontendUrl=http://localhost:8081
echo "Cargue los secretos nuevos:  source $ENVF"
