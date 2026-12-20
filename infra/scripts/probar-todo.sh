#!/usr/bin/env bash
# Proyecto Final, Componente 2: prueba de humo de TODO el sistema (make test). Cada fila es una
# comprobacion con resultado OK o FALLA; termina con codigo 1 si alguna falla.
# Uso (WSL, raiz del repo, tunel abierto):  infra/scripts/probar-todo.sh [archivo]
set -uo pipefail
source "$(dirname "$0")/comun-pf.sh"
source "$RAIZ/k8s/scripts/comun.sh"
SALIDA="${1:-$RAIZ/infra/evidencias/prueba-$(date -u +%Y%m%dT%H%M%SZ).txt}"
FALLAS=0
fila() { printf '%-58s %-28s %s\n' "$1" "$2" "$3"; [ "$3" = OK ] || FALLAS=$((FALLAS + 1)); }
es() { [ "$1" = "$2" ] && echo OK || echo FALLA; }
pf() { kubectl -n monitoreo port-forward "svc/$1" "$2" >/dev/null 2>&1 & echo $!; }
{
echo "Prueba de humo de LogiAndes - $(date -u '+%F %T') UTC"; echo
printf '%-58s %-28s %s\n' "Comprobacion" "Medido" "Resultado"
N=$(kubectl get nodes --no-headers 2>/dev/null | grep -c ' Ready'); fila "Nodos de Kubernetes listos (k8s1, k8s2, k8s3)" "$N" "$(es 3 "$N")"
# Los pods que terminan (Terminating) son normales justo despues de un reinicio: no cuentan como falla.
NL=$(kubectl get pods -A --no-headers 2>/dev/null | grep -Ev 'Running|Completed|Terminating' | wc -l); fila "Pods con problemas (no Running/Completed/Terminating)" "$NL" "$(es 0 "$NL")"
G=$(kubectl -n borde get deploy gateway -o jsonpath='{.status.readyReplicas}'); fila "Replicas listas del gateway del borde" "$G" "$(es 3 "$G")"
GN=$(kubectl -n borde get pods -l app=gateway -o jsonpath='{range .items[*]}{.spec.nodeName}{"\n"}{end}' | sort -u | wc -l)
fila "Nodos distintos con gateway" "$GN" "$( [ "$GN" -ge 2 ] && echo OK || echo FALLA)"
L=$(lider_pg); W=0
for n in pg1 pg2 pg3; do [ "$(ssh -o ConnectTimeout=5 "logiandes-$n" "sudo -u postgres psql -XAtq -c 'SELECT NOT pg_is_in_recovery()'" 2>/dev/null)" = t ] && W=$((W + 1)); done
fila "PostgreSQL: lider de Patroni" "${L:-ninguno}" "$( [ -n "$L" ] && echo OK || echo FALLA)"
fila "PostgreSQL: nodos escribibles (sin cerebro dividido)" "$W" "$(es 1 "$W")"
R2=$(ssh "logiandes-$L" 'sudo -u postgres pgbackrest --stanza=logiandes --repo=2 info --output=json' 2>/dev/null | jq -r '.[0].status.message // "error"')
fila "pgBackRest repo2 (almacenamiento S3 de la Tarea 4)" "$R2" "$(es ok "$R2")"
MQ=$(ssh logiandes-mq1 'docker compose -f /opt/logiandes-mq/compose/docker-compose.yml exec -T rabbitmq rabbitmqctl cluster_status --formatter json' 2>/dev/null | jq '.running_nodes | length')
fila "RabbitMQ: nodos en ejecucion" "$MQ" "$(es 3 "$MQ")"
TK=$(token integracion-farmasur)
fila "Keycloak: token de integracion-farmasur" "${#TK} caracteres" "$( [ "${#TK}" -gt 100 ] && echo OK || echo FALLA)"
TRAZA=$(python3 -c 'import secrets; print(secrets.token_hex(16))')   # traza muestreada a proposito (bandera 01)
R=$(curl -s --cacert "$CA" -w ' %{http_code}' -X POST "$API/pedidos" -H "Authorization: Bearer $TK" \
    -H "traceparent: 00-$TRAZA-$(python3 -c 'import secrets; print(secrets.token_hex(8))')-01" \
    -H 'Content-Type: application/json' -H 'X-Prueba: PF-humo' -d '{"cliente":"CLI-0001","destino":"Loja","total":99.90}')
C=${R##* }; P=$(echo "${R% *}" | jq -r .pedido_id 2>/dev/null)
fila "POST /api/pedidos por el NLB, WAF y JWT" "HTTP $C" "$(es 201 "$C")"
for _ in $(seq 1 30); do E=$(curl -s --cacert "$CA" -H "Authorization: Bearer $TK" "$API/pedidos/$P" | jq -r .estado); [ "$E" = CONFIRMADO ] && break; sleep 1; done
fila "SAGA del pedido $P" "$E" "$(es CONFIRMADO "$E")"
sleep 3
F=$(curl -s --cacert "$CA" -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $TK" "$API/pedidos/$P/factura")
fila "GET /api/pedidos/$P/factura (pedidos -> facturacion)" "HTTP $F" "$(es 200 "$F")"
S=$(curl -s --cacert "$CA" -o /dev/null -w '%{http_code}' -G "$API/pedidos" --data-urlencode "id=1' OR '1'='1" -H 'X-Prueba: PF-humo-sqli')
fila "WAF: inyeccion SQL bloqueada" "HTTP $S" "$(es 403 "$S")"
SN=$(curl -s --cacert "$CA" -o /dev/null -w '%{http_code}' -X POST "$API/pedidos" -H 'Content-Type: application/json' -d '{}')
fila "Pedido sin token rechazado" "HTTP $SN" "$(es 401 "$SN")"
P1=$(pf kps-prometheus 19090:9090); P2=$(pf loki 13100:3100); P3=$(pf tempo 13200:3200); sleep 5
REGLAS=$(curl -s localhost:19090/api/v1/rules | jq '[.data.groups[] | select(.name | startswith("slo-pedidos"))] | length')
fila "Prometheus: grupos de reglas del SLO cargados" "$REGLAS" "$(es 2 "$REGLAS")"
SLI=$(curl -s localhost:19090/api/v1/query --data-urlencode 'query=sli:pedidos_solicitudes:rate5m' | jq -r '.data.result | length')
fila "Prometheus: serie del SLI de pedidos" "$SLI" "$(es 1 "$SLI")"
MQM=$(curl -s localhost:19090/api/v1/query --data-urlencode 'query=count(up{job=~"rabbitmq.*"} == 1)' | jq -r '.data.result[0].value[1] // 0')
fila "Prometheus: objetivos de RabbitMQ arriba" "$MQM" "$(es 6 "$MQM")"
LK=$(curl -s -G localhost:13100/loki/api/v1/query --data-urlencode 'query=sum(count_over_time({namespace="logiandes"}[5m]))' | jq -r '.data.result[0].value[1] // 0')
fila "Loki: lineas de LogiAndes en 5 min" "$LK" "$( [ "${LK%.*}" -gt 0 ] 2>/dev/null && echo OK || echo FALLA)"
SP=$(curl -s "localhost:13200/api/traces/$TRAZA" | jq '[(.batches // .resourceSpans // [])[] | (.scopeSpans // .instrumentationLibrarySpans // [])[] | .spans[]?] | length' 2>/dev/null)
fila "Tempo: spans de la traza del pedido de prueba" "${SP:-0}" "$( [ "${SP:-0}" -ge 5 ] 2>/dev/null && echo OK || echo FALLA)"
kill "$P1" "$P2" "$P3" 2>/dev/null
echo; echo "Fallas: $FALLAS"
} | tee "$SALIDA"
grep -q '^Fallas: 0$' "$SALIDA"
