#!/usr/bin/env bash
# Copia la configuracion, los certificados y la cookie a mq1, mq2 y mq3 y arranca el cluster
# en orden (mq1 primero). Se ejecuta en WSL, desde la raiz del repositorio, con las variables de
# ~/.logiandes-servicios.env cargadas. Es idempotente: puede repetirse.
set -euo pipefail
RAIZ="$(cd "$(dirname "$0")/../.." && pwd)"
: "${MQ_ERLANG_COOKIE:?Cargue primero: source ~/.logiandes-servicios.env}"
DC='docker compose -f /opt/logiandes-mq/compose/docker-compose.yml'

for nodo in mq1 mq2 mq3; do
  echo "== $nodo: copiando configuracion, certificados y cookie"
  [ -f "$RAIZ/messaging/tls/$nodo/server.crt" ] || { echo "Falta messaging/tls/$nodo (ejecute generar-tls-mensajeria.sh)"; exit 1; }
  tar -C "$RAIZ/messaging" -czf - compose config definiciones prometheus \
    | ssh "logiandes-$nodo" 'tar -C /opt/logiandes-mq -xzf -'
  tar -C "$RAIZ/messaging/tls/$nodo" -czf - server.crt server.key ca.crt \
    | ssh "logiandes-$nodo" 'sudo rm -rf /opt/logiandes-mq/tls && mkdir -p /opt/logiandes-mq/tls && tar -C /opt/logiandes-mq/tls -xzf -'
  printf '%s' "$MQ_ERLANG_COOKIE" \
    | ssh "logiandes-$nodo" 'sudo install -d -m 0750 /opt/logiandes-mq/secretos && sudo tee /opt/logiandes-mq/secretos/.erlang.cookie >/dev/null'
  # La imagen oficial ejecuta RabbitMQ con el usuario 999: debe poder leer llaves y cookie.
  ssh "logiandes-$nodo" 'sudo chown -R 999:999 /opt/logiandes-mq/tls /opt/logiandes-mq/secretos /opt/logiandes-mq-datos \
    && sudo chmod 600 /opt/logiandes-mq/secretos/.erlang.cookie /opt/logiandes-mq/tls/server.key \
    && sudo chmod 644 /opt/logiandes-mq/tls/server.crt /opt/logiandes-mq/tls/ca.crt'
  ssh "logiandes-$nodo" "$DC pull -q rabbitmq"
done

for nodo in mq1 mq2 mq3; do
  echo "== $nodo: arrancando RabbitMQ"
  ssh "logiandes-$nodo" "$DC up -d rabbitmq"
  for i in $(seq 1 40); do
    if ssh "logiandes-$nodo" "$DC exec -T rabbitmq rabbitmq-diagnostics -q check_running" >/dev/null 2>&1; then
      echo "   $nodo en ejecucion"; break
    fi
    [ "$i" = 40 ] && { echo "   $nodo no arranco: revise  ssh logiandes-$nodo '$DC logs --tail 50 rabbitmq'"; exit 1; }
    sleep 5
  done
done

echo "== mq1: Prometheus (solo en 127.0.0.1:9090)"
ssh logiandes-mq1 "$DC --profile monitoreo up -d prometheus"

echo "== Estado del cluster"
ssh logiandes-mq1 "$DC exec -T rabbitmq rabbitmqctl cluster_status"
