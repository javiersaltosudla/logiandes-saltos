#!/bin/bash
# Ejecuta un respaldo de pgBackRest solo si este nodo es el primario (lider de Patroni).
# Uso (cron, usuario postgres): logiandes-respaldo.sh full|diff|incr [repo]
#   repo 1 (por defecto): Amazon S3 con el rol IAM de la instancia; se expira a continuacion.
#   repo 2: almacenamiento S3 compatible de la Tarea 4; la cuenta de respaldo no puede borrar,
#           por eso no se expira aqui (ver logiandes-expirar-repo2.sh y el ciclo de vida del bucket).
set -euo pipefail
TIPO="${1:-diff}"
REPO="${2:-1}"
if [ "$REPO" = 2 ] && [ ! -f /etc/pgbackrest/conf.d/repo2.conf ]; then
  echo "$(hostname): repo2 no configurado; no se ejecuta el respaldo."; exit 0
fi
if curl -fsS -m 3 -o /dev/null http://127.0.0.1:8008/primary; then
  pgbackrest --stanza=logiandes --repo="${REPO}" --type="${TIPO}" backup
  # expire-auto=n cuando el repo2 esta configurado: la expiracion del repo1 se hace aqui.
  if [ "$REPO" = 1 ]; then pgbackrest --stanza=logiandes --repo=1 expire; fi
else
  echo "$(hostname): no es el primario; no se ejecuta el respaldo ${TIPO} en repo${REPO}."
fi
