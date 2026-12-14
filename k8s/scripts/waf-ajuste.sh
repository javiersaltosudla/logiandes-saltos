#!/usr/bin/env bash
# Paso 1: trafico LEGITIMO por el borde y analisis del registro de auditoria de ModSecurity.
# Uso:  k8s/scripts/waf-ajuste.sh <etiqueta> [cantidad]
#   etiqueta: deteccion-1 (antes de exclusiones), deteccion-2 (despues), bloqueo (modo On)
# Deja k8s/evidencias/01-waf-<etiqueta>.log (registro del gateway) y .txt (trafico y analisis).
set -euo pipefail
source "$(dirname "$0")/comun.sh"
etiqueta="${1:?Uso: waf-ajuste.sh <etiqueta> [cantidad]}"; cantidad="${2:-60}"
modo=$(kubectl -n borde get configmap borde-modo -o jsonpath='{.data.MODSEC_RULE_ENGINE}')
inicio=$(date -u +%FT%TZ)
{
  echo "== Modo del WAF: $modo | BLOCKING_PARANOIA=1, DETECTION_PARANOIA=2 | $inicio"
  TOKEN=$(token integracion-farmasur) python3 "$K8S/pruebas/trafico-legitimo.py" "$cantidad"
  sleep 3
  kubectl -n borde logs --tail=-1 -l app=gateway -c nginx --since-time="$inicio" > "$EV/01-waf-$etiqueta.log"
  echo; echo "== Analisis del registro de auditoria"
  python3 "$K8S/scripts/analizar-waf.py" "$EV/01-waf-$etiqueta.log" --bloqueo-pl 1
} | tee "$EV/01-waf-$etiqueta.txt"
