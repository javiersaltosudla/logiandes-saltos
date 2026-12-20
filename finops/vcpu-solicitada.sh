#!/usr/bin/env bash
# Proyecto Final, Componente 6: vCPU que solicitan los pods de LogiAndes (namespaces logiandes y borde)
# en la ultima ventana, minimo y maximo. Es la "capacidad" que el escalado de pods hace subir y bajar.
# Uso (tunel abierto), justo al terminar load/ejecutar.sh rampa pf:  finops/vcpu-solicitada.sh [ventana=30m]
set -euo pipefail
source "$(dirname "$0")/../k8s/scripts/comun.sh"
V="${1:-30m}"
if ! curl -s -o /dev/null http://127.0.0.1:9090/-/ready; then
  kubectl -n monitoreo port-forward svc/kps-prometheus 9090:9090 >/dev/null 2>&1 & PF=$!; sleep 4
  trap 'kill $PF 2>/dev/null' EXIT
fi
S='sum(kube_pod_container_resource_requests{namespace=~"logiandes|borde",resource="cpu"} * on (namespace, pod) group_left() (kube_pod_status_phase{phase="Running"} == 1))'
q() { curl -s http://127.0.0.1:9090/api/v1/query --data-urlencode "query=$1" | jq -r '.data.result[0].value[1] // "sin datos"'; }
echo "Ventana: ultimos $V"
echo "vCPU solicitadas ahora ........ $(q "$S")"
echo "vCPU solicitadas minimo ....... $(q "min_over_time(($S)[$V:30s])")"
echo "vCPU solicitadas maximo ....... $(q "max_over_time(($S)[$V:30s])")"
echo "Replicas maximas por servicio:"
curl -s http://127.0.0.1:9090/api/v1/query --data-urlencode \
  "query=max_over_time(sum by (deployment) (kube_deployment_status_replicas_ready{namespace=~\"logiandes|borde\"})[$V:30s])" \
  | jq -r '.data.result[] | "  \(.metric.deployment): \(.value[1])"'
