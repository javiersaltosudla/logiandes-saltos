#!/usr/bin/env bash
# Instala Istio 1.32 (perfil minimal: istiod) con k8s/istio/instalacion.yaml y verifica el plano de control.
set -euo pipefail
source "$(dirname "$0")/comun.sh"
istioctl install -y -f "$K8S/istio/instalacion.yaml"
kubectl -n istio-system rollout status deploy/istiod --timeout=180s
istioctl version
