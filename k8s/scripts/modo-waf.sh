#!/usr/bin/env bash
# Cambia el modo del WAF y reinicia el gateway.  Uso:  k8s/scripts/modo-waf.sh DetectionOnly|On
# El cambio queda en k8s/borde/modo-waf.env (versionado en Git) y se aplica con kubectl apply -k.
set -euo pipefail
source "$(dirname "$0")/comun.sh"
modo="${1:?Uso: modo-waf.sh DetectionOnly|On}"
case "$modo" in DetectionOnly|On) ;; *) echo "Modo invalido: $modo"; exit 1;; esac
sed -i "s/^MODSEC_RULE_ENGINE=.*/MODSEC_RULE_ENGINE=$modo/" "$K8S/borde/modo-waf.env"
kubectl apply -k "$K8S" >/dev/null
kubectl -n borde rollout restart deploy/gateway
kubectl -n borde rollout status deploy/gateway --timeout=180s
kubectl -n borde exec deploy/gateway -c nginx -- sh -c 'grep -h "^SecRuleEngine" /etc/modsecurity.d/*.conf 2>/dev/null | sort -u; env | grep -E "^(MODSEC_RULE_ENGINE|BLOCKING_PARANOIA|DETECTION_PARANOIA|ANOMALY_INBOUND)="'
