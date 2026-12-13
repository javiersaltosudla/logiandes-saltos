#!/usr/bin/env bash
# Despliegue completo en el orden correcto: espacios de nombres -> secretos -> todo lo demas.
set -euo pipefail
source "$(dirname "$0")/comun.sh"
kubectl apply -f "$K8S/base/00-namespaces.yaml"
"$K8S/scripts/crear-secretos.sh"
kubectl apply -k "$K8S"
marca "Esperando los despliegues (Keycloak tarda 1 a 3 minutos en el primer arranque)..."
for d in $(kubectl -n logiandes get deploy -o name); do kubectl -n logiandes rollout status "$d" --timeout=240s; done
kubectl -n identidad rollout status deploy/keycloak --timeout=420s
kubectl -n borde rollout status deploy/gateway --timeout=180s
kubectl get pods -n logiandes -o wide; kubectl get pods -n borde; kubectl get pods -n identidad
