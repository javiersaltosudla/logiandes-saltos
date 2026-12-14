#!/usr/bin/env bash
# Paso 4, prueba de rafaga: k6 a 200 solicitudes/s durante 30 s desde WSL (una IP: la del bastion,
# por el tunel) y, al mismo tiempo, un cliente normal desde OTRA IP (el propio nodo) que debe
# seguir recibiendo 200: la limitacion es por IP y el servicio no se degrada.
set -euo pipefail
source "$(dirname "$0")/comun.sh"
cd "$RAIZ"
T=$(token integracion-farmasur)
PEDIDO=$(curl -s --cacert "$CA" -X POST "$API/pedidos" -H "Authorization: Bearer $T" \
  -H 'Content-Type: application/json' -d '{"cliente":"CLI-0001","destino":"Quito","total":42.5}' | jq -r .pedido_id)
marca "Pedido de prueba: $PEDIDO. Cliente normal desde el nodo (otra IP) durante la rafaga..."
# En el nodo no esta la CA de laboratorio: -k solo omite verificar el certificado; aqui interesa el codigo HTTP.
ssh logiandes-k8s1 "read -r T; for i in \$(seq 1 15); do
  curl -s -k -o /dev/null -w '%{http_code} %{time_total}s\n' \
    --resolve api.logiandes.local:30443:$NODO_IP -H \"Authorization: Bearer \$T\" -H 'X-Prueba: P3-normal' \
    https://api.logiandes.local:30443/api/pedidos/$PEDIDO; sleep 2; done" <<< "$T" > "$EV/05-cliente-normal.txt" &
NORMAL=$!
INICIO=$(date -u +%FT%TZ)
SSL_CERT_FILE="$CA" k6 run --quiet -e TOKEN="$T" -e PEDIDO="$PEDIDO" k8s/pruebas/rafaga.js | tee "$EV/05-rafaga-k6.txt"
wait $NORMAL || true
echo "== Cliente normal desde $NODO_IP durante la rafaga (codigo y tiempo)"; cat "$EV/05-cliente-normal.txt"
echo "== Registro del gateway desde $INICIO"
kubectl -n borde logs --tail=-1 -l app=gateway -c nginx --since-time="$INICIO" > "$EV/05-gateway.log"
printf 'Solicitudes P3-rafaga: 200=%s 429=%s\n' \
  "$(grep 'prueba=P3-rafaga' "$EV/05-gateway.log" | grep -c '" 200 ')" \
  "$(grep 'prueba=P3-rafaga' "$EV/05-gateway.log" | grep -c '" 429 ')"
grep -m2 'limiting requests' "$EV/05-gateway.log" || true
echo "== Estado despues de la rafaga (READY y RESTARTS)"
kubectl -n logiandes get pods -l app=pedidos-api -o wide
kubectl -n borde get pods -l app=gateway -o wide
kubectl -n borde get events --sort-by=.lastTimestamp 2>/dev/null | grep -iE 'unhealthy|readiness|liveness' | tail -n 5 || true
