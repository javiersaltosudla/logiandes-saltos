#!/usr/bin/env bash
# Agrega a ~/.logiandes-servicios.env (sin borrar nada) los secretos nuevos de la Tarea 6:
#   PG_PASS_KEYCLOAK      rol keycloak en PostgreSQL
#   KC_ADMIN_PASSWORD     administrador temporal de Keycloak (admin-temporal)
#   KC_PASS_CLIENTE1, KC_PASS_DESPACHADOR1, KC_PASS_AUDITOR1  usuarios de prueba del realm
# Los secretos de los clientes confidenciales los agrega configurar-keycloak.sh.
set -euo pipefail
ARCHIVO="$HOME/.logiandes-servicios.env"
[ -f "$ARCHIVO" ] || { echo "No existe $ARCHIVO (se crea en la Tarea 5 con messaging/scripts/generar-secretos.sh)"; exit 1; }
umask 077
for v in PG_PASS_KEYCLOAK KC_ADMIN_PASSWORD KC_PASS_CLIENTE1 KC_PASS_DESPACHADOR1 KC_PASS_AUDITOR1; do
  if grep -q "^export $v=" "$ARCHIVO"; then echo "  $v ya existe"; continue; fi
  echo "export $v=$(openssl rand -hex 16)" >> "$ARCHIVO"; echo "  $v agregado"
done
chmod 600 "$ARCHIVO"
echo "Listo. Cargue las variables:  source $ARCHIVO"
