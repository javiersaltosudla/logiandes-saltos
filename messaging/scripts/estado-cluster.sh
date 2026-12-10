#!/usr/bin/env bash
# Evidencia del cluster (WSL): nodos, colas de quorum con su lider y miembros, politicas,
# usuarios, permisos y listeners TLS. Uso: messaging/scripts/estado-cluster.sh [messaging/evidencias/01-estado-cluster.txt]
set -uo pipefail
SALIDA="${1:-/dev/stdout}"
CTL() { ssh logiandes-mq1 "docker compose -f /opt/logiandes-mq/compose/docker-compose.yml exec -T rabbitmq $*"; }
{
  echo "######## Nodos del cluster"; CTL rabbitmqctl cluster_status
  echo; echo "######## Listeners (AMQPS 5671 y HTTPS 15671; sin 5672)"; CTL rabbitmq-diagnostics -q listeners
  echo; echo "######## Colas (tipo, lider, miembros, mensajes)"
  CTL rabbitmqctl list_queues -p logiandes name type leader members online messages --formatter pretty_table
  echo; echo "######## Politicas"; CTL rabbitmqctl list_policies -p logiandes --formatter pretty_table
  echo; echo "######## Exchanges"; CTL rabbitmqctl list_exchanges -p logiandes name type --formatter pretty_table
  echo; echo "######## Usuarios"; CTL rabbitmqctl list_users --formatter pretty_table
  echo; echo "######## Permisos (configure / write / read)"; CTL rabbitmqctl list_permissions -p logiandes --formatter pretty_table
  echo; echo "######## Permisos de topico"; CTL rabbitmqctl list_topic_permissions -p logiandes --formatter pretty_table
} > "$SALIDA" 2>&1
[ "$SALIDA" = /dev/stdout ] || echo "Evidencia guardada en $SALIDA"
