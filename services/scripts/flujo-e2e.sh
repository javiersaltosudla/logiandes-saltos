#!/usr/bin/env bash
# Proyecto Final, Componente 5: flujo de extremo a extremo con un USUARIO real del portal.
#   1. token de usuario: inicio de sesion de cliente1 en Keycloak por el portal (codigo + PKCE,
#      k8s/scripts/pkce.py); se reutiliza ~/.logiandes-token-usuario si aun no vence;
#   2. crea un pedido por el borde (NLB, TLS, WAF, JWT) con una cabecera traceparent propia: asi se
#      conoce el trace_id ANTES de empezar y la traza queda muestreada (bandera 01);
#   3. sigue la SAGA hasta CONFIRMADO, consulta la factura (llamada sincrona pedidos -> facturacion) y
#      busca la notificacion en su base;
#   4. imprime el trace_id y las consultas para Grafana (Tempo y Loki).
# Uso (WSL, raiz del repo, tunel abierto):  services/scripts/flujo-e2e.sh [destino]
set -euo pipefail
source "$(dirname "$0")/../../k8s/scripts/comun.sh"
DESTINO="${1:-Loja}"
TOKEN_ARCH="$HOME/.logiandes-token-usuario"
SALIDA="$RAIZ/services/evidencias/flujo-e2e-$(date -u +%Y%m%dT%H%M%SZ).txt"; mkdir -p "$(dirname "$SALIDA")"
vigente() { [ -s "$TOKEN_ARCH" ] && python3 - "$TOKEN_ARCH" <<'PY'
import base64, json, sys, time
p = open(sys.argv[1]).read().split(".")[1]; p += "=" * (-len(p) % 4)
sys.exit(0 if json.loads(base64.urlsafe_b64decode(p))["exp"] - time.time() > 45 else 1)
PY
}
if ! vigente; then
  marca "Se necesita un token de usuario: inicie sesion como cliente1 en el navegador"
  python3 "$RAIZ/k8s/scripts/pkce.py"
fi
TK=$(cat "$TOKEN_ARCH")
TRAZA=$(python3 -c 'import secrets; print(secrets.token_hex(16))')
SPAN=$(python3 -c 'import secrets; print(secrets.token_hex(8))')
lider() {
  for n in pg1 pg2 pg3; do
    ssh -o ConnectTimeout=5 "logiandes-$n" "sudo -u postgres patronictl -c /etc/patroni/patroni.yml list -f json" 2>/dev/null \
      | python3 -c 'import sys, json; print(next((m["Member"] for m in json.load(sys.stdin) if m.get("Role") == "Leader"), ""))' && return 0
  done
}
q() { echo "$2" | ssh "logiandes-$L" "sudo -u postgres psql -XAtq -F ' | ' -d $1 -f -"; }
{
  echo "== Flujo de extremo a extremo - $(date -u '+%F %T') UTC"
  echo "usuario: $(claims "$TK" | jq -r '.preferred_username + "  (cliente: " + .azp + ", roles: " + (.realm_access.roles | join(",")) + ")"')"
  echo "trace_id: $TRAZA"
  T0=$(date +%s.%N)
  R=$(curl -s --cacert "$CA" -w '\n%{http_code} %{time_total}' -X POST "$API/pedidos" \
       -H "Authorization: Bearer $TK" -H 'Content-Type: application/json' \
       -H "traceparent: 00-$TRAZA-$SPAN-01" -H 'X-Prueba: PF-e2e' \
       -d "{\"cliente\":\"CLI-0001\",\"destino\":\"$DESTINO\",\"total\":120.50}")
  echo "POST /api/pedidos -> HTTP $(echo "$R" | tail -1 | cut -d' ' -f1) en $(echo "$R" | tail -1 | cut -d' ' -f2) s: $(echo "$R" | head -1)"
  P=$(echo "$R" | head -1 | jq -r .pedido_id)
  [ "$P" != null ] || { echo "No se creo el pedido"; exit 1; }
  for i in $(seq 1 40); do
    E=$(curl -s --cacert "$CA" -H "Authorization: Bearer $TK" "$API/pedidos/$P")
    S=$(echo "$E" | jq -r .estado); [ "$S" = CONFIRMADO ] || [ "$S" = CANCELADO ] && break; sleep 0.5
  done
  echo "SAGA terminada en $(python3 -c "import time; print(round(time.time() - $T0, 2))") s: estado $S"
  echo "$E" | jq '{pedido_id, estado, saga, vehiculo, transiciones}'
  # Facturacion y notificaciones pueden estar en 0 replicas (KEDA, escalado a cero): la factura llega
  # cuando el consumidor arranca. Se espera hasta 120 s y se mide cuanto tardo desde el POST.
  for i in $(seq 1 60); do
    F=$(curl -s --cacert "$CA" -H "Authorization: Bearer $TK" "$API/pedidos/$P/factura")
    [ "$(echo "$F" | jq '.facturas | length' 2>/dev/null)" -gt 0 ] 2>/dev/null && break
    sleep 2
  done
  echo "Factura disponible $(python3 -c "import time; print(round(time.time() - $T0, 1))") s despues del POST"
  echo "GET /api/pedidos/$P/factura:"
  echo "$F" | jq .
  L=$(lider)
  echo "Factura en svc_facturacion (primario $L):"; q svc_facturacion "SELECT numero, pedido_id, total, emitida_en FROM facturas WHERE pedido_id = $P"
  echo "Notificaciones en svc_notificaciones:"; q svc_notificaciones "SELECT pedido_id, tipo, canal FROM notificaciones WHERE pedido_id = $P"
  echo
  echo "Grafana (kubectl -n monitoreo port-forward svc/kps-grafana 3000:80):"
  echo "  Explore -> Tempo -> TraceQL:  {trace:id=\"$TRAZA\"}   (o pegue el trace_id en la busqueda)"
  echo "  Explore -> Loki:              {namespace=\"logiandes\"} |= \"trace_id=$TRAZA\""
} | tee "$SALIDA"
echo "Evidencia: $SALIDA"
