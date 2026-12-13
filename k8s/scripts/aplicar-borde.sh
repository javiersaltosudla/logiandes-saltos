#!/usr/bin/env bash
# Aplica cambios del borde (plantilla de Nginx o exclusiones del CRS) y reinicia el gateway.
# Las ConfigMaps montadas con subPath no se actualizan solas: hace falta el reinicio.
set -euo pipefail
source "$(dirname "$0")/comun.sh"
kubectl apply -k "$K8S" >/dev/null
kubectl -n borde rollout restart deploy/gateway
kubectl -n borde rollout status deploy/gateway --timeout=180s
echo "Exclusiones activas:"
kubectl -n borde exec deploy/gateway -c nginx -- grep -E '^SecRule' /etc/modsecurity.d/owasp-crs/rules/REQUEST-900-EXCLUSION-RULES-BEFORE-CRS.conf || echo "  (ninguna)"
