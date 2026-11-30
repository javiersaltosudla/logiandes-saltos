#!/usr/bin/env bash
# Registra cada 2 s el estado de salud de los nodos segun el balanceador.
# Uso: ./vigilar-targets.sh <arn-del-target-group> [archivo-de-salida]
set -u
TG="${1:?Uso: ./vigilar-targets.sh <arn-del-target-group> [archivo]}"
OUT="${2:-evidencia-targets.log}"

: > "$OUT"
while true; do
  estado=$(aws elbv2 describe-target-health --target-group-arn "$TG" \
    --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State]' \
    --output text | tr '\t\n' ': ')
  echo "$(date +%T) $estado" | tee -a "$OUT"
  sleep 2
done
