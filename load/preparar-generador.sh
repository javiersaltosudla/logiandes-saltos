#!/usr/bin/env bash
# Tarea 7 (Preparacion): deja app-1 lista como generador de carga.
#   1. Lee la IP privada de app-1 (de ~/.ssh/logiandes.conf), la escribe en k8s/borde/generador-carga.vars
#      y reaplica el borde: esa IP, y solo esa, queda exenta de la limitacion de tasa por IP.
#   2. Instala k6 v2.4.0 en app-1 (binario oficial de GitHub, con verificacion SHA-256).
#   3. Agrega a /etc/hosts de app-1: api.logiandes.local y auth.logiandes.local -> NLB interno del borde
#      (Proyecto Final, 10.0.11.250; en la Tarea 7 era el NodePort de k8s1, 10.0.11.50).
#   4. Copia los scripts de k6 y la CA de laboratorio a /opt/logiandes-carga (sin secretos).
#   5. Prueba de humo: 20 pedidos/s durante 15 s; deben ser todos 201 y ningun 429.
# Uso (WSL, raiz del repositorio, tunel abierto, secretos cargados):  load/preparar-generador.sh
set -euo pipefail
source "$(dirname "$0")/../k8s/scripts/comun.sh"
K6_VERSION=v2.4.0
IP=$(ssh -G logiandes-app-1 | awk '/^hostname /{print $2}')
[[ "$IP" =~ ^10\.0\.1[12]\.[0-9]+$ ]] || { echo "No se pudo leer la IP de app-1 ($IP). Revise ~/.ssh/logiandes.conf"; exit 1; }
marca "1. IP de app-1: $IP -> k8s/borde/generador-carga.vars y reinicio del gateway"
sed -i "s/^GENERADOR_CARGA_IP=.*/GENERADOR_CARGA_IP=$IP/" "$K8S/borde/generador-carga.vars"
"$K8S/scripts/aplicar-borde.sh" >/dev/null
# Proyecto Final: el reinicio deja replicas apagandose (35 s) y nodos nuevos que el NLB aun no marca sanos
# (2 comprobaciones de 10 s). Se espera a que el reparto del NLB se estabilice antes de la prueba de humo.
sleep 45
kubectl -n borde exec deploy/gateway -c nginx -- grep -A3 'geo \$generador_carga' /etc/nginx/conf.d/default.conf

marca "2-4. k6 $K6_VERSION, /etc/hosts y archivos en app-1"
ssh logiandes-app-1 "set -e
  if ! k6 version 2>/dev/null | grep -q '$K6_VERSION'; then
    cd \$(mktemp -d)
    curl -sSLO https://github.com/grafana/k6/releases/download/$K6_VERSION/k6-$K6_VERSION-linux-amd64.tar.gz
    curl -sSLO https://github.com/grafana/k6/releases/download/$K6_VERSION/k6-$K6_VERSION-checksums.txt
    grep ' k6-$K6_VERSION-linux-amd64.tar.gz\$' k6-$K6_VERSION-checksums.txt | sha256sum --check
    tar xzf k6-$K6_VERSION-linux-amd64.tar.gz && sudo install -m 0755 k6-$K6_VERSION-linux-amd64/k6 /usr/local/bin/k6
  fi
  sudo sed -i '/api.logiandes.local/d' /etc/hosts
  echo '${BORDE_IP:-10.0.11.250} api.logiandes.local auth.logiandes.local' | sudo tee -a /etc/hosts >/dev/null
  sudo install -d -o deploy -g deploy /opt/logiandes-carga /opt/logiandes-carga/resultados
  k6 version"
scp -q "$RAIZ"/load/*.js "$CA" logiandes-app-1:/opt/logiandes-carga/
ssh logiandes-app-1 'ls -l /opt/logiandes-carga'

marca "5. Prueba de humo desde app-1 (20 pedidos/s, 15 s)"
ssh logiandes-app-1 "read -r KC_SECRET; export KC_SECRET; cd /opt/logiandes-carga && \
  SSL_CERT_FILE=/opt/logiandes-carga/ca.crt k6 run --quiet -e ID=humo humo.js" <<< "${KC_SECRET_FARMASUR:?Cargue ~/.logiandes-servicios.env}" \
  | tee "$RAIZ/load/resultados/humo.txt"
echo "Esperado: respuestas_201 = pedidos_enviados (unos 300) y respuestas_4xx = 0 (ningun 429)."
