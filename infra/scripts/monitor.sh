#!/usr/bin/env bash
# Consulta el balanceador cada segundo y registra hora, codigo HTTP, tiempo de respuesta y nodo.
# Uso: ./monitor.sh <dns-del-balanceador> [archivo-de-salida]
set -u
LB="${1:?Uso: ./monitor.sh <dns-del-balanceador> [archivo]}"
OUT="${2:-evidencia-failover.log}"

echo "hora,codigo,tiempo_s,nodo" | tee "$OUT"
while true; do
  hora=$(date +%T)
  resp=$(curl -s -m 2 -w '|%{http_code}|%{time_total}' "http://$LB/")
  cuerpo=${resp%%|*}
  resto=${resp#*|}
  codigo=${resto%%|*}
  tiempo=${resto##*|}
  nodo=$(printf '%s' "$cuerpo" | grep -o 'nodo-[a-z0-9-]*' || echo 'sin-respuesta')
  echo "$hora,$codigo,$tiempo,$nodo" | tee -a "$OUT"
  sleep 1
done
