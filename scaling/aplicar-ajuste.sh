#!/usr/bin/env bash
# Paso 5: activa un ajuste de escalado y lo aplica.  Uso:  scaling/aplicar-ajuste.sh A1|A2|A3|A4
# Quita el "#" de la(s) linea(s) "# AJUSTE <id>" en scaling/kustomization.yaml (cambio versionado en
# Git), muestra el resultado y lo aplica. Para volver atras: git checkout scaling/kustomization.yaml
set -euo pipefail
source "$(dirname "$0")/../k8s/scripts/comun.sh"
id="${1:?Uso: aplicar-ajuste.sh A1|A2|A3|A4}"
K="$RAIZ/scaling/kustomization.yaml"
grep -q "# AJUSTE $id\$" "$K" || { echo "Ajuste desconocido: $id"; exit 1; }
sed -i -E "s|^#(  - path: ajustes/.*# AJUSTE $id)\$|\1|" "$K"
sed -i 's/^patches: \[\]$/patches:/' "$K"
echo "== Ajustes activos en scaling/kustomization.yaml"; grep -E '^  - path: ajustes/' "$K"
kubectl apply -k "$RAIZ/scaling"
echo "== Configuracion resultante"
kubectl -n logiandes get hpa pedidos-api -o jsonpath='{range .spec.metrics[*]}{.type}{" "}{.containerResource.target.averageUtilization}{.pods.target.averageValue}{"\n"}{end}'
kubectl -n logiandes get hpa pedidos-api -o jsonpath='{"scaleUp: "}{.spec.behavior.scaleUp}{"\nscaleDown: "}{.spec.behavior.scaleDown}{"\n"}'
kubectl -n logiandes get hpa keda-hpa-rastreo -o jsonpath='{"rastreo scaleUp: "}{.spec.behavior.scaleUp}{"\nrastreo scaleDown: "}{.spec.behavior.scaleDown}{"\n"}'
kubectl -n logiandes get scaledobject -o custom-columns=NOMBRE:.metadata.name,MIN:.spec.minReplicaCount,MAX:.spec.maxReplicaCount,COOLDOWN:.spec.cooldownPeriod,POLLING:.spec.pollingInterval
