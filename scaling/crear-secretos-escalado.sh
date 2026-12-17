#!/usr/bin/env bash
# Tarea 7 (Preparacion). Crea, SIN versionar nada:
#   1. dos contrasenas nuevas en ~/.logiandes-servicios.env (solo si no existen): MQ_PASS_KEDA y
#      GRAFANA_ADMIN_PASSWORD;
#   2. el usuario keda-monitor en RabbitMQ: etiqueta "monitoring" y permisos vacios (^$ ^$ ^$) en el
#      vhost logiandes -> solo puede LEER estadisticas de las colas por la API HTTPS (15671);
#   3. el Secret logiandes/keda-rabbitmq (lo usa la TriggerAuthentication de KEDA) con la URL de la API,
#      el usuario, la contrasena y la CA de laboratorio para validar el certificado de RabbitMQ;
#   4. el namespace monitoreo y el Secret monitoreo/grafana-admin (usuario y contrasena de Grafana).
# Uso (WSL, raiz del repositorio, tunel abierto):  scaling/crear-secretos-escalado.sh && source ~/.logiandes-servicios.env
set -euo pipefail
source "$(dirname "$0")/../k8s/scripts/comun.sh"
ENVF="$HOME/.logiandes-servicios.env"
[ -f "$ENVF" ] || { echo "No existe $ENVF (Tarea 5)."; exit 1; }
nueva() { grep -q "^export $1=" "$ENVF" || { echo "export $1=$(openssl rand -hex 20)" >> "$ENVF"; echo "   $1 agregada a $ENVF"; }; }
echo "== 1. Contrasenas nuevas (no se muestran)"
nueva MQ_PASS_KEDA; nueva GRAFANA_ADMIN_PASSWORD
# shellcheck disable=SC1090
source "$ENVF"

echo "== 2. Usuario de solo lectura de estadisticas en RabbitMQ"
CTL() { ssh logiandes-mq1 "docker compose -f /opt/logiandes-mq/compose/docker-compose.yml exec -T rabbitmq $*"; }
CTL rabbitmqctl add_user keda-monitor "'$MQ_PASS_KEDA'" >/dev/null 2>&1 \
  || CTL rabbitmqctl change_password keda-monitor "'$MQ_PASS_KEDA'" >/dev/null
CTL rabbitmqctl set_user_tags keda-monitor monitoring
CTL rabbitmqctl set_permissions -p logiandes keda-monitor "'^\$'" "'^\$'" "'^\$'"
CTL rabbitmqctl list_user_permissions keda-monitor
# Prueba: la API devuelve la cola (la contrasena viaja por la entrada estandar, no en la linea de comandos).
# -k solo en esta prueba local en mq1 (127.0.0.1): KEDA si valida el certificado con la CA.
ssh logiandes-mq1 'read -r P; curl -s -k -u "keda-monitor:$P" https://127.0.0.1:15671/api/queues/logiandes/q.facturacion' \
  <<< "$MQ_PASS_KEDA" | jq '{cola: .name, mensajes: .messages, consumidores: .consumers}'

echo "== 3. Secret de KEDA (namespace logiandes)"
kubectl -n logiandes create secret generic keda-rabbitmq \
  --from-literal=host=https://10.0.21.40:15671 --from-literal=username=keda-monitor \
  --from-literal=password="$MQ_PASS_KEDA" --from-literal=tls=enable --from-file=ca="$CA" \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n logiandes get secret keda-rabbitmq

echo "== 4. Namespace monitoreo y Secret de Grafana"
kubectl create namespace monitoreo --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl label namespace monitoreo proyecto=logiandes --overwrite >/dev/null
kubectl -n monitoreo create secret generic grafana-admin --from-literal=admin-user=admin \
  --from-literal=admin-password="$GRAFANA_ADMIN_PASSWORD" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n monitoreo get secret grafana-admin
echo "Listo. Cargue las variables nuevas en esta terminal:  source $ENVF"
