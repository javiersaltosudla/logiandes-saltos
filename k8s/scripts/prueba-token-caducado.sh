#!/usr/bin/env bash
# P4c: token caducado. Envoy (jwt_authn del sidecar de Istio) tolera por defecto 60 s de desfase de
# reloj al validar exp (clock_skew_seconds = 60; RequestAuthentication no lo expone). Por eso un token
# de integracion-farmasur (vida de 120 s) se prueba dos veces:
#   - a exp + 5 s  -> todavia se acepta (200): dentro de la tolerancia
#   - a exp + 65 s -> se rechaza (401 Jwt_is_expired): fuera de la tolerancia
# Lo llama pruebas-seguridad.sh; tambien se puede ejecutar solo. Reemplaza la fila P4c del resumen.
set -uo pipefail
source "$(dirname "$0")/comun.sh"
RES="$EV/04-resumen-pruebas.txt"; touch "$RES"
CURL=(curl -s --cacert "$CA" -o /tmp/cuerpo.$$ -w '%{http_code}')
TV=$(token integracion-farmasur); EXP=$(claims "$TV" | jq .exp)
marca "P4c: token con exp=$EXP. Prueba a exp+5 s y a exp+65 s (unos 3 minutos)..."
sleep $(( EXP + 5 - $(date +%s) ))
c1=$("${CURL[@]}" "$API/pedidos/1" -H "Authorization: Bearer $TV" -H 'X-Prueba: P4-caducado-tolerancia')
sleep $(( EXP + 65 - $(date +%s) ))
t0=$(date -u +%FT%TZ)
c2=$("${CURL[@]}" "$API/pedidos/1" -H "Authorization: Bearer $TV" -H 'X-Prueba: P4-caducado'); sleep 4
{ echo "Token de integracion-farmasur: exp=$EXP ($(date -u -d @"$EXP" +%T) UTC), vida de 120 s"
  echo "Uso a exp+5 s  -> HTTP $c1   (dentro de la tolerancia de reloj de Envoy: 60 s)"
  echo "Uso a exp+65 s -> HTTP $c2   ($(date -u +%T) UTC)"; cat /tmp/cuerpo.$$; echo
  echo "Registro del proxy de pedidos-api:"
  kubectl -n logiandes logs --tail=-1 -l app=pedidos-api -c istio-proxy --since-time="$t0" | grep -E '" 401 ' | tail -n 2
} > "$EV/04-p4c-token-caducado.txt"
case "$c2" in 401) r=OK;; *) r=REVISAR;; esac
sed -i '/^P4c /d' "$RES"
printf '%-4s %-42s esperado=%-24s obtenido=%-6s %s\n' P4c "Token caducado (exp + 65 s)" "401 (proxy de pedidos)" "$c2" "$r" | tee -a "$RES"
rm -f /tmp/cuerpo.$$
