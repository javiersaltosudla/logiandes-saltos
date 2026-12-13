#!/usr/bin/env bash
# Construye la imagen de los servicios en WSL (Docker Desktop) y la importa en el containerd del
# nodo k3s por SSH. No hay registro de imagenes: los despliegues usan imagePullPolicy: Never.
set -euo pipefail
RAIZ="$(cd "$(dirname "$0")/../.." && pwd)"
IMG=logiandes/servicios:t6
docker build -q -t "$IMG" "$RAIZ/services"
docker save "$IMG" | gzip -1 | ssh logiandes-k8s1 'gunzip | sudo k3s ctr images import -'
ssh logiandes-k8s1 "sudo k3s crictl images | grep -E 'IMAGE|logiandes/servicios'"
