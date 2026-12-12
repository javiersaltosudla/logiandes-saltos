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
MQ='docker compose -f /opt/logiandes-mq/compose/docker-compose.yml exec -T rabbitmq'
CTL="$MQ rabbitmqctl"
# --no-table-headers evita que la cabecera "name" se tome como una cola. Todo el ciclo corre en una sola sesion ssh.
ssh logiandes-mq1 "for c in \$($CTL list_queues -p logiandes -q --no-table-headers name); do $CTL purge_queue -p logiandes -q \$c; done"
# Reparte de nuevo los lideres entre los tres nodos (despues de reiniciar un nodo quedan concentrados en los otros dos).
ssh logiandes-mq1 "$MQ rabbitmq-queues rebalance quorum" >/dev/null 2>&1 || true
echo "Colas con mensajes (debe quedar vacio):"
ssh logiandes-mq1 "$CTL list_queues -p logiandes -q --no-table-headers name messages" | awk '$2 != 0'
echo "Lideres por nodo (las 30 colas):"
ssh logiandes-mq1 "$CTL list_queues -p logiandes -q --no-table-headers leader" | sort | uniq -c
echo "Lider de cada cola de negocio:"
ssh logiandes-mq1 "$CTL list_queues -p logiandes -q --no-table-headers name leader" | grep -Ev 'reintento|dlq' | sort
