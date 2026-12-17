#!/usr/bin/env bash
# Construye la imagen de los servicios en WSL (Docker Desktop) y la importa en el containerd de CADA
# nodo k3s por SSH. No hay registro de imagenes: los despliegues usan imagePullPolicy: Never, asi que
# la imagen debe existir en todos los nodos donde el escalado pueda crear un pod (Tarea 7: k8s1 y k8s2).
set -euo pipefail
RAIZ="$(cd "$(dirname "$0")/../.." && pwd)"
IMG=logiandes/servicios:t7
NODOS="${NODOS:-k8s1 k8s2}"
docker build -q -t "$IMG" "$RAIZ/services"
for n in $NODOS; do
  echo "== Importando $IMG en $n"
  docker save "$IMG" | gzip -1 | ssh "logiandes-$n" 'gunzip | sudo k3s ctr images import -'
  ssh "logiandes-$n" "sudo k3s crictl images | grep -E 'IMAGE|logiandes/servicios'"
done
