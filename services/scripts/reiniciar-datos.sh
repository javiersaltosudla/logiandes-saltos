#!/usr/bin/env bash
# Deja las seis bases y las colas en cero antes de la prueba final (WSL). Pide confirmacion.
set -euo pipefail
read -rp "Se borraran pedidos, facturas, outbox y mensajes de las colas. Escriba SI para continuar: " r
[ "$r" = "SI" ] || exit 1
L=$(ssh logiandes-pg1 'pgctl list -f json' | jq -r '.[] | select(.Role=="Leader") | .Member')
SQL="$(cd "$(dirname "$0")/.." && pwd)/sql/90-reiniciar.sql"
for b in svc_pedidos svc_credito svc_despacho svc_rastreo svc_facturacion svc_notificaciones; do
  ssh "logiandes-$L" "sudo -u postgres psql -XAtq -d $b -f -" < "$SQL" 2>&1 | grep -v NOTICE || true
  echo "   $b en cero"
done
CTL='docker compose -f /opt/logiandes-mq/compose/docker-compose.yml exec -T rabbitmq rabbitmqctl'
for c in $(ssh logiandes-mq1 "$CTL list_queues -p logiandes -q name"); do
  ssh logiandes-mq1 "$CTL purge_queue -p logiandes $c" >/dev/null
done
echo "Colas vaciadas:"; ssh logiandes-mq1 "$CTL list_queues -p logiandes -q name messages" | awk '$2 != 0' || true
