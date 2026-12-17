#!/usr/bin/env bash
# Tarea 7: comprueba que cada pieza del escalado lee sus metricas.
#   scaling/verificar.sh metricas   -> Preparacion: kubectl top, objetivos de Prometheus y metrica del adaptador
#   scaling/verificar.sh hpa        -> Paso 2: estado del HPA de pedidos-api (metricas actuales y objetivo)
#   scaling/verificar.sh keda       -> Paso 3: ScaledObjects, HPA creados por KEDA y API de metricas externas
set -uo pipefail
source "$(dirname "$0")/../k8s/scripts/comun.sh"
case "${1:-metricas}" in
  metricas)
    echo "== kubectl top (metrics-server de k3s)"; kubectl top nodes; kubectl top pods -n logiandes --containers | head -n 14
    echo "== Objetivos de Prometheus por trabajo (activos / caidos)"
    kubectl -n monitoreo exec sts/prometheus-kps-prometheus -c prometheus -- \
      wget -qO- 'http://127.0.0.1:9090/api/v1/targets?state=active' | \
      jq -r '.data.activeTargets | group_by(.scrapePool) | .[] | "\(.[0].scrapePool)  arriba=\([.[]|select(.health=="up")]|length) caidos=\([.[]|select(.health!="up")]|length)"'
    echo "== Metrica del adaptador: http_requests_per_second por pod de logiandes"
    kubectl get --raw "/apis/custom.metrics.k8s.io/v1beta1/namespaces/logiandes/pods/*/http_requests_per_second" | \
      jq -r '.items[] | "\(.describedObject.name)  \(.value)"' ;;
  hpa)
    kubectl -n logiandes get hpa pedidos-api
    kubectl -n logiandes describe hpa pedidos-api | sed -n '/Metrics:/,/Events:/p' ;;
  keda)
    kubectl -n logiandes get scaledobject,triggerauthentication
    kubectl -n logiandes get hpa
    echo "== Valor que KEDA lee de cada cola (API external.metrics.k8s.io)"
    for so in facturacion rastreo notificaciones; do
      m=$(kubectl -n logiandes get hpa "keda-hpa-$so" -o jsonpath='{.spec.metrics[0].external.metric.name}' 2>/dev/null)
      v=$(kubectl get --raw "/apis/external.metrics.k8s.io/v1beta1/namespaces/logiandes/$m?labelSelector=scaledobject.keda.sh%2Fname%3D$so" 2>/dev/null | jq -r '.items[0].value // "sin dato"')
      echo "   $so: metrica=$m valor=$v"
    done
    kubectl -n logiandes get deploy facturacion rastreo notificaciones ;;
  *) echo "Uso: verificar.sh metricas|hpa|keda"; exit 1 ;;
esac
