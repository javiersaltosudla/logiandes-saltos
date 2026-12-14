#!/usr/bin/env bash
# Paso 1: ataques de CONTROL con el WAF en DetectionOnly. Demuestran que ModSecurity inspecciona la
# URL y el cuerpo JSON; sin esta prueba, un registro "limpio" con trafico legitimo no permitiria
# concluir que no hubo falsos positivos (podria significar que el WAF no estaba inspeccionando).
# Las solicitudes llevan X-Prueba: analizar-waf.py las muestra, pero NUNCA propone excluirlas.
# Deja k8s/evidencias/01-waf-control.log y .txt
set -euo pipefail
source "$(dirname "$0")/comun.sh"
modo=$(kubectl -n borde get configmap borde-modo -o jsonpath='{.data.MODSEC_RULE_ENGINE}')
T0=$(date -u +%FT%TZ); T=$(token integracion-farmasur)
{
  echo "== Modo del WAF: $modo | $T0"
  curl -s -o /dev/null -w 'SQLi en URL (sin token):  HTTP %{http_code}\n' --cacert "$CA" -G "$API/pedidos" \
    --data-urlencode "id=1' OR '1'='1" -H 'X-Prueba: control-sqli'
  curl -s -o /dev/null -w 'XSS en cuerpo JSON:       HTTP %{http_code}\n' --cacert "$CA" -X POST "$API/pedidos" \
    -H "Authorization: Bearer $T" -H 'Content-Type: application/json' -H 'X-Prueba: control-xss' \
    -d '{"cliente":"CLI-0001","destino":"Quito","total":1,"observaciones":"<script>alert(1)</script>"}'
  sleep 3
  kubectl -n borde logs --tail=-1 -l app=gateway -c nginx --since-time="$T0" > "$EV/01-waf-control.log"
  echo; echo "== Analisis del registro de auditoria"
  python3 "$K8S/scripts/analizar-waf.py" "$EV/01-waf-control.log" --bloqueo-pl 1
} | tee "$EV/01-waf-control.txt"
