#!/usr/bin/env bash
# Copia el kubeconfig del nodo k3s a ~/.kube/logiandes-t6.yaml (permisos 600), apuntando al
# tunel SSH local (https://127.0.0.1:6443; el certificado de k3s incluye 127.0.0.1).
# Uso:  k8s/scripts/kubeconfig.sh && export KUBECONFIG=~/.kube/logiandes-t6.yaml
set -euo pipefail
DEST="$HOME/.kube/logiandes-t6.yaml"
mkdir -p "$HOME/.kube"; umask 077
ssh logiandes-k8s1 'sudo cat /etc/rancher/k3s/k3s.yaml' > "$DEST"
chmod 600 "$DEST"
echo "Kubeconfig en $DEST. Con el tunel abierto:"
KUBECONFIG="$DEST" kubectl get nodes -o wide
