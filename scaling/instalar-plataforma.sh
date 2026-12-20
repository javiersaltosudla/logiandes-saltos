#!/usr/bin/env bash
# Tarea 7 (Preparacion). Instala con Helm, en versiones fijas, la plataforma de escalado y medicion:
#   - kube-prometheus-stack 96.2.2 (Prometheus, Grafana, kube-state-metrics, node-exporter) en monitoreo;
#   - prometheus-adapter 5.4.4 (metrica http_requests_per_second para el HPA) en monitoreo;
#   - KEDA 2.21.1 en keda;
#   - observability/: PodMonitor de los sidecars de Istio y tablero de Grafana como codigo.
# metrics-server ya viene con k3s (API metrics.k8s.io): se comprueba con kubectl top.
# Requisitos: tunel abierto, scaling/crear-secretos-escalado.sh ejecutado.
set -euo pipefail
source "$(dirname "$0")/../k8s/scripts/comun.sh"
kubectl -n monitoreo get secret grafana-admin >/dev/null 2>&1 || { echo "Falta monitoreo/grafana-admin: ejecute scaling/crear-secretos-escalado.sh"; exit 1; }
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update >/dev/null
helm repo add kedacore https://kedacore.github.io/charts --force-update >/dev/null
helm repo update >/dev/null

marca "kube-prometheus-stack (3 a 6 minutos)..."
helm upgrade --install kps prometheus-community/kube-prometheus-stack --version 96.2.2 \
  -n monitoreo --create-namespace -f "$RAIZ/scaling/valores/kube-prometheus-stack.yaml" --wait --timeout 12m
marca "prometheus-adapter..."
helm upgrade --install prometheus-adapter prometheus-community/prometheus-adapter --version 5.4.4 \
  -n monitoreo -f "$RAIZ/scaling/valores/prometheus-adapter.yaml" --wait --timeout 5m
marca "KEDA..."
helm upgrade --install keda kedacore/keda --version 2.21.1 \
  -n keda --create-namespace -f "$RAIZ/scaling/valores/keda.yaml" --wait --timeout 6m
marca "observability/ (PodMonitor de Istio y tablero de Grafana)..."
kubectl apply -k "$RAIZ/observability"

echo "== Versiones instaladas"; helm list -A
echo "== APIs de metricas registradas (deben decir True)"
kubectl get apiservice v1beta1.metrics.k8s.io v1beta1.custom.metrics.k8s.io v1beta1.external.metrics.k8s.io
echo "== Pods de la plataforma"; kubectl get pods -n monitoreo -o wide; kubectl get pods -n keda -o wide
echo "== metrics-server (kubectl top)"; kubectl top nodes; kubectl top pods -n logiandes --containers | sed -n "1,12p"
