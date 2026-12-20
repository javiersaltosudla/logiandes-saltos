#!/usr/bin/env bash
# Proyecto Final, Componente 3. Instala la observabilidad completa sobre la plataforma de la Tarea 7
# (scaling/instalar-plataforma.sh ya ejecutado), en versiones fijas y namespace monitoreo:
#   1. etiqueta k8s3 como nodo de observabilidad;
#   2. kube-prometheus-stack con Alertmanager y las fuentes Loki y Tempo (valores T7 + valores PF);
#   3. Loki 3.6 (registros), Tempo 2.9 (trazas), colector de OpenTelemetry 0.160 (trazas -> Tempo y
#      metricas RED) y Alloy 1.23 (lleva los registros de los pods a Loki);
#   4. observability/ como codigo (reglas de SLO, ServiceMonitor y tableros);
#   5. reinicia los servicios de LogiAndes para que empiecen a enviar trazas.
# Uso (WSL, raiz del repo, tunel abierto):  observability/instalar-observabilidad.sh
set -euo pipefail
source "$(dirname "$0")/../k8s/scripts/comun.sh"
NODO_OBS="${NODO_OBS:-k8s3}"

marca "Nodo de observabilidad: $NODO_OBS"
kubectl label node "$NODO_OBS" logiandes.io/rol=observabilidad --overwrite

helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update >/dev/null
helm repo add grafana https://grafana.github.io/helm-charts --force-update >/dev/null
helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts --force-update >/dev/null
helm repo update >/dev/null

marca "Loki (registros)..."
helm upgrade --install loki grafana/loki --version 6.55.0 -n monitoreo \
  -f "$RAIZ/observability/valores/loki.yaml" --wait --timeout 8m
marca "Tempo (trazas)..."
helm upgrade --install tempo grafana/tempo --version 1.24.4 -n monitoreo \
  -f "$RAIZ/observability/valores/tempo.yaml" --wait --timeout 6m
marca "Colector de OpenTelemetry..."
helm upgrade --install otel open-telemetry/opentelemetry-collector --version 0.173.0 -n monitoreo \
  -f "$RAIZ/observability/valores/otel-collector.yaml" --wait --timeout 6m
marca "Alloy (envio de registros a Loki)..."
helm upgrade --install alloy grafana/alloy --version 1.17.0 -n monitoreo \
  -f "$RAIZ/observability/valores/alloy.yaml" --wait --timeout 6m
marca "kube-prometheus-stack con Alertmanager y fuentes Loki/Tempo (mueve Prometheus y Grafana a $NODO_OBS)..."
helm upgrade --install kps prometheus-community/kube-prometheus-stack --version 96.2.2 -n monitoreo \
  -f "$RAIZ/scaling/valores/kube-prometheus-stack.yaml" \
  -f "$RAIZ/observability/valores/kps-proyecto-final.yaml" --wait --timeout 12m
marca "observability/ como codigo (reglas, ServiceMonitor, tableros)..."
kubectl apply -k "$RAIZ/observability"

marca "Reinicio de los servicios para activar las trazas..."
kubectl -n logiandes rollout restart deployment
kubectl -n logiandes rollout status deployment --timeout=6m

echo "== Versiones";        helm list -n monitoreo
echo "== Pods y nodo";      kubectl -n monitoreo get pods -o wide
echo "== Reglas";           kubectl -n monitoreo get prometheusrule slo-pedidos
echo "== Colector: spans recibidos (debe crecer con trafico)"
kubectl -n monitoreo logs deploy/otel-collector --tail=5 || true
echo "Grafana:       kubectl -n monitoreo port-forward svc/kps-grafana 3000:80"
echo "Alertmanager:  kubectl -n monitoreo port-forward svc/kps-alertmanager 9093:9093"
echo "Prometheus:    kubectl -n monitoreo port-forward svc/kps-prometheus 9090:9090"
