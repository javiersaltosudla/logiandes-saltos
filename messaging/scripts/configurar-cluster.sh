#!/usr/bin/env bash
# Configura el cluster ya formado (se ejecuta en WSL, una vez, con ~/.logiandes-servicios.env cargado):
#   1. Borra el usuario guest y crea el administrador.
#   2. Importa la topologia como codigo (messaging/definiciones/topologia.json).
#   3. Crea un usuario por servicio con permisos limitados a sus exchanges y colas, y permisos de
#      topico: cada servicio solo puede publicar las claves de enrutamiento de su dominio.
#   4. Reparte los lideres de las colas de quorum entre los tres nodos.
set -euo pipefail
: "${MQ_ADMIN_PASSWORD:?Cargue primero: source ~/.logiandes-servicios.env}"
VH=logiandes
CTL() { ssh logiandes-mq1 "docker compose -f /opt/logiandes-mq/compose/docker-compose.yml exec -T rabbitmq $*"; }

usuario() {  # usuario <nombre> <contrasena>
  CTL rabbitmqctl add_user "'$1'" "'$2'" >/dev/null 2>&1 || CTL rabbitmqctl change_password "'$1'" "'$2'" >/dev/null
  echo "   usuario $1 listo"
}

echo "== 1. Usuarios administrativos"
CTL rabbitmqctl delete_user guest >/dev/null 2>&1 || true
usuario admin "$MQ_ADMIN_PASSWORD"
CTL rabbitmqctl set_user_tags admin administrator

echo "== 2. Topologia como codigo"
# desplegar-nodos.sh ya copio el JSON a /opt/logiandes-mq/definiciones/ en cada nodo.
ssh logiandes-mq1 'docker compose -f /opt/logiandes-mq/compose/docker-compose.yml cp /opt/logiandes-mq/definiciones/topologia.json rabbitmq:/tmp/topologia.json'
CTL rabbitmqctl import_definitions /tmp/topologia.json
CTL rabbitmqctl set_permissions -p $VH admin "'.*'" "'.*'" "'.*'"

echo "== 3. Un usuario por servicio (configure / write / read) y permisos de topico"
# Nadie declara recursos (configure ^$): la topologia solo cambia por codigo.
usuario svc-pedidos "$MQ_PASS_PEDIDOS"
CTL rabbitmqctl set_permissions -p $VH svc-pedidos "'^\$'" "'^logiandes\.(eventos|comandos|reintentos)\$'" "'^q\.saga-pedidos\$'"
CTL rabbitmqctl set_topic_permissions -p $VH svc-pedidos logiandes.eventos "'^pedido\.'" "'.*'"
CTL rabbitmqctl set_topic_permissions -p $VH svc-pedidos logiandes.comandos "'^(credito|despacho)\.'" "'.*'"

for s in credito despacho; do
  S=$(echo $s | tr a-z A-Z); var="MQ_PASS_$S"
  usuario svc-$s "${!var}"
  CTL rabbitmqctl set_permissions -p $VH svc-$s "'^\$'" "'^logiandes\.(eventos|reintentos)\$'" "'^q\.$s\$'"
  CTL rabbitmqctl set_topic_permissions -p $VH svc-$s logiandes.eventos "'^$s\.'" "'.*'"
done

for s in rastreo facturacion notificaciones; do
  S=$(echo $s | tr a-z A-Z); var="MQ_PASS_$S"
  usuario svc-$s "${!var}"
  CTL rabbitmqctl set_permissions -p $VH svc-$s "'^\$'" "'^logiandes\.reintentos\$'" "'^q\.$s\$'"
done

echo "== 4. Lideres de las colas de quorum repartidos entre los nodos"
ssh logiandes-mq1 'docker compose -f /opt/logiandes-mq/compose/docker-compose.yml exec -T rabbitmq rabbitmq-queues rebalance quorum' || true

echo "Listo. Revise con messaging/scripts/estado-cluster.sh"
