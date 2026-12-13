#!/usr/bin/env bash
# Paso 4: plan de pruebas de seguridad contra el entorno PROPIO (la rafaga va aparte: rafaga.sh).
# Cada prueba guarda en k8s/evidencias/04-<id>.txt la solicitud (sin tokens completos), la respuesta
# y el registro del control que actuo. Al final imprime una tabla esperado/obtenido.
# Requisitos: WAF en modo On (modo-waf.sh On), tunel abierto, secretos cargados.
set -uo pipefail
source "$(dirname "$0")/comun.sh"
RES="$EV/04-resumen-pruebas.txt"; : > "$RES"
CURL=(curl -s --cacert "$CA" -o /tmp/cuerpo.$$ -w '%{http_code}')
resultado() { printf '%-4s %-42s esperado=%-24s obtenido=%-6s %s\n' "$1" "$2" "$3" "$4" "$5" | tee -a "$RES"; }
ok() { case "$2" in *"$1"*) echo OK;; *) echo REVISAR;; esac; }
espera() { sleep "${1:-4}"; }   # los proxies escriben el registro con un pequeno retraso
desde() { date -u +%FT%TZ; }

TF=$(token integracion-farmasur); TA=$(token integracion-auditoria)
[ "${#TF}" -gt 100 ] && [ "${#TA}" -gt 100 ] || { echo "No se obtuvieron los tokens"; exit 1; }
PEDIDO=$("${CURL[@]}" -X POST "$API/pedidos" -H "Authorization: Bearer $TF" -H 'Content-Type: application/json' \
  -d '{"cliente":"CLI-0002","destino":"Cuenca","total":80}' >/dev/null; jq -r .pedido_id /tmp/cuerpo.$$)
marca "Pedido de control: $PEDIDO"

# P1 Inyeccion SQL ------------------------------------------------------------------------------
t0=$(desde); c=$("${CURL[@]}" -G "$API/pedidos" --data-urlencode "id=1' OR '1'='1" -H 'X-Prueba: P1-sqli'); espera
{ echo "Solicitud: GET $API/pedidos?id=1' OR '1'='1   (X-Prueba: P1-sqli, sin token)"; echo "Respuesta: HTTP $c"
  echo "Registro de auditoria de ModSecurity (reglas del CRS que actuaron):"
  kubectl -n borde logs -l app=gateway -c nginx --since-time="$t0" | grep '{"transaction"' | grep 'P1-sqli' \
    | sed 's/^[^{]*//' | jq -r '.transaction | "unique_id=\(.unique_id) http_code=\(.response.http_code)", (.messages[] | "  regla \(.details.ruleId): \(.message)")'
} > "$EV/04-p1-sqli.txt"
resultado P1 "Inyeccion SQL" "403 (WAF)" "$c" "$(ok 403 "$c")"

# P2 XSS ----------------------------------------------------------------------------------------
t0=$(desde); c=$("${CURL[@]}" -G "$API/pedidos" --data-urlencode "q=<script>alert(1)</script>" -H 'X-Prueba: P2-xss'); espera
{ echo "Solicitud: GET $API/pedidos?q=<script>alert(1)</script>   (X-Prueba: P2-xss, sin token)"; echo "Respuesta: HTTP $c"
  echo "Registro de auditoria de ModSecurity:"
  kubectl -n borde logs -l app=gateway -c nginx --since-time="$t0" | grep '{"transaction"' | grep 'P2-xss' \
    | sed 's/^[^{]*//' | jq -r '.transaction | "unique_id=\(.unique_id) http_code=\(.response.http_code)", (.messages[] | "  regla \(.details.ruleId): \(.message)")'
} > "$EV/04-p2-xss.txt"
resultado P2 "XSS" "403 (WAF)" "$c" "$(ok 403 "$c")"

# P4a Sin token ---------------------------------------------------------------------------------
t0=$(desde); c=$("${CURL[@]}" -D /tmp/cab.$$ "$API/pedidos/$PEDIDO" -H 'X-Prueba: P4-sin-token'); espera 2
{ echo "Solicitud: GET $API/pedidos/$PEDIDO sin cabecera Authorization"; echo "Respuesta: HTTP $c"
  grep -i '^www-authenticate' /tmp/cab.$$; cat /tmp/cuerpo.$$
  echo "Registro del gateway:"; kubectl -n borde logs -l app=gateway -c nginx --since-time="$t0" | grep 'prueba=P4-sin-token'
} > "$EV/04-p4a-sin-token.txt"
resultado P4a "Sin token" "401 (gateway)" "$c" "$(ok 401 "$c")"

# P4b Token alterado (se cambia un caracter de la firma) ------------------------------------------
MALO="${TF%?}$( [ "${TF: -1}" = A ] && echo B || echo A )"
t0=$(desde); c=$("${CURL[@]}" "$API/pedidos/$PEDIDO" -H "Authorization: Bearer $MALO" -H 'X-Prueba: P4-alterado'); espera
{ echo "Solicitud: GET $API/pedidos/$PEDIDO con el JWT de integracion-farmasur alterado (ultimo caracter de la firma)"
  echo "Respuesta: HTTP $c"; cat /tmp/cuerpo.$$; echo
  echo "Registro del proxy de pedidos-api (Istio, validacion JWT):"
  kubectl -n logiandes logs -l app=pedidos-api -c istio-proxy --since-time="$t0" | grep -E '" 401 ' | tail -n 3
} > "$EV/04-p4b-token-alterado.txt"
resultado P4b "Token alterado" "401 (proxy de pedidos)" "$c" "$(ok 401 "$c")"

# P5 Rol insuficiente: auditor intenta escribir; y control positivo: auditor lee --------------------
t0=$(desde)
c=$("${CURL[@]}" -X POST "$API/pedidos" -H "Authorization: Bearer $TA" -H 'Content-Type: application/json' \
    -H 'X-Prueba: P5-auditor-escribe' -d '{"cliente":"CLI-0003","destino":"Loja","total":10}')
cl=$("${CURL[@]}" "$API/pedidos/$PEDIDO" -H "Authorization: Bearer $TA" -H 'X-Prueba: P5-auditor-lee'); espera
{ echo "Token de integracion-auditoria (rol auditor): $(claims "$TA" | jq -c '{azp, aud, roles: .realm_access.roles}')"
  echo "POST $API/pedidos -> HTTP $c   (operacion de escritura)"; echo "GET  $API/pedidos/$PEDIDO -> HTTP $cl   (lectura permitida)"
  echo "Registro del proxy de pedidos-api:"
  kubectl -n logiandes logs -l app=pedidos-api -c istio-proxy --since-time="$t0" | grep -E '"(POST|GET) /pedidos' | tail -n 4
} > "$EV/04-p5-rol.txt"
resultado P5 "Rol insuficiente (auditor escribe)" "403 (AuthorizationPolicy)" "$c" "$(ok 403 "$c")"
resultado P5c "Control: auditor lee" "200" "$cl" "$(ok 200 "$cl")"

# P6 Conexion sin certificado: pod fuera de la malla llama directamente a facturacion -------------------
SONDA='import urllib.request as u
for url in ("http://facturacion.logiandes.svc.cluster.local:8080/facturas/1", "http://pedidos-api.logiandes.svc.cluster.local:8000/healthz"):
    try:
        r = u.urlopen(url, timeout=5); print(url, "->", r.status, r.read()[:80])
    except Exception as e:
        print(url, "->", type(e).__name__, e)'
ESTAT='pilot-agent request GET stats | grep -E "^listener\.0\.0\.0\.0_15006\.(downstream_cx_total|no_filter_chain_match|server_ssl_socket_factory\.ssl_context_update_by_sds)|ssl\.connection_error|ssl\.handshake" | head -n 8'
FPOD=$(kubectl -n logiandes get pod -l app=facturacion -o jsonpath='{.items[0].metadata.name}')
antes=$(kubectl -n logiandes exec "$FPOD" -c istio-proxy -- sh -c "$ESTAT")
sal=$(kubectl -n intruso run intruso --image=docker.io/logiandes/servicios:t6 --image-pull-policy=Never \
      --restart=Never --rm -i --quiet --command -- python -c "$SONDA" 2>&1)
despues=$(kubectl -n logiandes exec "$FPOD" -c istio-proxy -- sh -c "$ESTAT")
{ echo "Pod intruso (espacio de nombres intruso, SIN sidecar ni certificado de la malla):"; echo "$sal"
  echo; echo "Contadores del proxy de facturacion ($FPOD) ANTES:"; echo "$antes"
  echo "DESPUES:"; echo "$despues"
  echo; echo "Politica efectiva sobre facturacion:"; istioctl x describe pod "$FPOD" -n logiandes 2>/dev/null | head -n 20
} > "$EV/04-p6-sin-certificado.txt"
linea=$(echo "$sal" | grep 'facturas/1' | awk -F'-> ' '{print $2}')
if echo "$linea" | grep -qE '^(ConnectionResetError|RemoteDisconnected|URLError|TimeoutError|OSError|BadStatusLine)'; then r=OK; else r=REVISAR; fi
resultado P6 "Conexion sin certificado (pod sin malla)" "conexion rechazada" "$(echo "$linea" | cut -d' ' -f1)" "$r"

# P7 Identidad no autorizada: notificaciones invoca a facturacion (y a pedidos-api) --------------------
t0=$(desde)
sal=$(kubectl -n logiandes exec deploy/notificaciones -c servicio -- python -c "$SONDA" 2>&1); espera
{ echo "Desde el pod de notificaciones (identidad cluster.local/ns/logiandes/sa/notificaciones, con mTLS):"; echo "$sal"
  echo; echo "Registro del proxy de facturacion:"
  kubectl -n logiandes logs -l app=facturacion -c istio-proxy --since-time="$t0" --prefix | grep -E '" 403 ' | tail -n 3
} > "$EV/04-p7-identidad.txt"
case "$sal" in *facturas/1*403*) r=OK;; *) r=REVISAR;; esac
resultado P7 "Identidad no autorizada (notificaciones)" "403 (AuthorizationPolicy)" "$(echo "$sal" | grep facturas | grep -o '403' | head -1)" "$r"

# P8 Control positivo: el gateway -> pedidos-api -> facturacion (unica ruta permitida) -------------------
t0=$(desde); c=$("${CURL[@]}" "$API/pedidos/$PEDIDO/factura" -H "Authorization: Bearer $TF" -H 'X-Prueba: P8-factura'); espera
{ echo "GET $API/pedidos/$PEDIDO/factura con token de integracion-farmasur -> HTTP $c"; cat /tmp/cuerpo.$$; echo
  echo "Registro del proxy de facturacion (llamada de pedidos-api):"
  kubectl -n logiandes logs -l app=facturacion -c istio-proxy --since-time="$t0" --prefix | grep '/facturas/' | tail -n 2
} > "$EV/04-p8-ruta-permitida.txt"
resultado P8 "Control: pedidos-api -> facturacion" "200" "$c" "$(ok 200 "$c")"

# P9 Consola de administracion de Keycloak: no se publica en el borde ------------------------------
t0=$(desde); c=$(curl -s --cacert "$CA" -o /dev/null -w '%{http_code}' -H 'X-Prueba: P9-admin' "https://auth.logiandes.local:8443/admin/master/console/"); espera 2
{ echo "GET https://auth.logiandes.local:8443/admin/master/console/ -> HTTP $c"
  echo "Registro del gateway:"; kubectl -n borde logs -l app=gateway -c nginx --since-time="$t0" | grep 'prueba=P9-admin'
} > "$EV/04-p9-admin.txt"
resultado P9 "Consola admin de Keycloak por el borde" "403 (gateway)" "$c" "$(ok 403 "$c")"

# P4c Token caducado (integracion-farmasur vive 120 s): al final para no alargar las demas pruebas ----
marca "Esperando 125 s a que caduque un token nuevo de integracion-farmasur (P4c)..."
TV=$(token integracion-farmasur); sleep 125
t0=$(desde); c=$("${CURL[@]}" "$API/pedidos/$PEDIDO" -H "Authorization: Bearer $TV" -H 'X-Prueba: P4-caducado'); espera
{ echo "Token emitido con exp=$(claims "$TV" | jq .exp) (vida de 120 s); usado a las $(date -u +%T) UTC"
  echo "Respuesta: HTTP $c"; cat /tmp/cuerpo.$$; echo
  echo "Registro del proxy de pedidos-api:"
  kubectl -n logiandes logs -l app=pedidos-api -c istio-proxy --since-time="$t0" | grep -E '" 401 ' | tail -n 2
} > "$EV/04-p4c-token-caducado.txt"
resultado P4c "Token caducado" "401 (proxy de pedidos)" "$c" "$(ok 401 "$c")"

rm -f /tmp/cuerpo.$$ /tmp/cab.$$
echo; echo "Resumen en $RES"
