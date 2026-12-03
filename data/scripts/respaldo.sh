#!/bin/bash
# Ejecuta un respaldo de pgBackRest solo si este nodo es el primario (lider de Patroni).
# Uso (cron, usuario postgres): logiandes-respaldo.sh full|diff|incr
set -euo pipefail
TIPO="${1:-diff}"
if curl -fsS -m 3 -o /dev/null http://127.0.0.1:8008/primary; then
  pgbackrest --stanza=logiandes --type="${TIPO}" backup
else
  echo "$(hostname): no es el primario; no se ejecuta el respaldo ${TIPO}."
fi
