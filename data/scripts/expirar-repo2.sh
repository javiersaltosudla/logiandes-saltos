#!/bin/bash
# Expiracion del repo2 con la cuenta svc-pgbackrest-expire (la unica que puede borrar objetos).
# Su clave no se guarda en los nodos: el operador la ingresa en cada ejecucion y llega a
# pgBackRest como variable de entorno, que tiene prioridad sobre el archivo de configuracion.
# Uso (en el primario): sudo logiandes-expirar-repo2.sh [opciones extra de pgbackrest]
#   p. ej. --repo2-retention-full=1 para forzar la expiracion en la prueba
set -euo pipefail
read -rsp "Clave secreta de svc-pgbackrest-expire: " SECRETO; echo
sudo -u postgres env PGBACKREST_REPO2_S3_KEY=svc-pgbackrest-expire \
  PGBACKREST_REPO2_S3_KEY_SECRET="$SECRETO" \
  pgbackrest --stanza=logiandes --repo=2 --log-level-console=info "$@" expire
unset SECRETO
sudo -u postgres pgbackrest --stanza=logiandes --repo=2 info
