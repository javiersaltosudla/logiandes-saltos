#!/usr/bin/env bash
# Tarea 7, Paso 5: mide el ARRANQUE EN FRIO de facturacion (de 0 replicas a factura emitida).
#   scaling/arranque-en-frio.sh [etiqueta]
# 1. Espera a que KEDA haya bajado facturacion a 0 replicas (cooldownPeriod sin mensajes).
# 2. Crea UN pedido por el borde (token de integracion-farmasur) y toma la hora t0.
# 3. Cada segundo mira: replicas pedidas por KEDA, replicas listas y si la factura ya existe
#    (GET /api/pedidos/<id>/factura, que responde facturacion-consulta aunque el consumidor este en 0).
# Resultado: linea de tiempo en scaling/evidencias/arranque-en-frio-<etiqueta>.txt
set -euo pipefail
source "$(dirname "$0")/../k8s/scripts/comun.sh"
ET="${1:-inicial}"; OUT="$RAIZ/scaling/evidencias/arranque-en-frio-$ET.txt"
rep() { kubectl -n logiandes get deploy facturacion -o jsonpath="{.spec.replicas} {.status.readyReplicas}"; }
marca "Esperando a que facturacion este en 0 replicas (hasta 10 min)..."
# Cero de verdad: el despliegue en 0 Y ningun pod vivo (un pod en Terminating todavia consume mensajes).
pods() { kubectl -n logiandes get pods -l app=facturacion --no-headers 2>/dev/null | wc -l; }
for _ in $(seq 1 120); do read -r spec _ <<< "$(rep) x"; [ "${spec:-1}" = "0" ] && [ "$(pods)" = "0" ] && break; sleep 5; done
[ "$(rep | cut -d' ' -f1)" = "0" ] && [ "$(pods)" = "0" ] || { echo "facturacion no bajo a 0 (o quedan pods terminando): revise cooldownPeriod y la cola q.facturacion"; exit 1; }
T=$(token integracion-farmasur)
{
echo "Arranque en frio de facturacion ($ET) - $(date -u +%FT%TZ)"
t0=$(date +%s.%N)
P=$(curl -s --cacert "$CA" -X POST "$API/pedidos" -H "Authorization: Bearer $T" -H 'Content-Type: application/json' \
      -d '{"cliente":"CLI-0001","destino":"Quito","total":42.5}' | jq -r .pedido_id)
echo "t=0.0 s     pedido $P creado (facturacion en 0 replicas)"
escala=""; listo=""; factura=""
for _ in $(seq 1 240); do
  sleep 1
  t=$(echo "$(date +%s.%N) - $t0" | bc); read -r spec ready <<< "$(rep) 0"
  if [ -z "$escala" ] && [ "${spec:-0}" -ge 1 ]; then escala=$t; printf 't=%5.1f s   KEDA pide %s replica(s)\n' "$t" "$spec"; fi
  if [ -z "$listo" ] && [ "${ready:-0}" -ge 1 ]; then listo=$t; printf 't=%5.1f s   primera replica lista (readinessProbe OK)\n' "$t"; fi
  n=$(curl -s --cacert "$CA" "$API/pedidos/$P/factura" -H "Authorization: Bearer $T" | jq -r '.facturas | length' 2>/dev/null || echo 0)
  if [ "${n:-0}" -ge 1 ]; then factura=$t; printf 't=%5.1f s   factura emitida\n' "$t"; break; fi
done
[ -n "$factura" ] || echo "La factura no aparecio en 240 s (revise los registros de facturacion)."
printf 'RESUMEN %s: KEDA reacciona en %s s; pod listo en %s s; factura en %s s\n' "$ET" "${escala:-?}" "${listo:-?}" "${factura:-?}"
echo "== Eventos del despliegue"
kubectl -n logiandes get events --field-selector involvedObject.kind=Deployment,involvedObject.name=facturacion \
  --sort-by=.lastTimestamp | tail -n 4
} | tee "$OUT"
