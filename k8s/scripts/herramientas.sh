#!/usr/bin/env bash
# Instala en WSL (~/.local/bin) las herramientas de la Tarea 6, con versiones fijas:
#   kubectl v1.34.13 (misma version que k3s), istioctl 1.32.1, k6 (ultima version publicada) y,
#   desde la Tarea 7, Helm v3.22.1 (instala Prometheus, Grafana, el adaptador y KEDA).
set -euo pipefail
BIN="$HOME/.local/bin"; mkdir -p "$BIN"; cd "$(mktemp -d)"
KUBECTL_VERSION=v1.34.13
ISTIO_VERSION=1.32.1
HELM_VERSION=v3.22.1

if ! "$BIN/kubectl" version --client 2>/dev/null | grep -q "$KUBECTL_VERSION"; then
  curl -sSLO "https://dl.k8s.io/release/$KUBECTL_VERSION/bin/linux/amd64/kubectl"
  curl -sSLO "https://dl.k8s.io/release/$KUBECTL_VERSION/bin/linux/amd64/kubectl.sha256"
  echo "$(cat kubectl.sha256)  kubectl" | sha256sum --check
  install -m 0755 kubectl "$BIN/kubectl"
fi

if ! "$BIN/istioctl" version --remote=false 2>/dev/null | grep -q "$ISTIO_VERSION"; then
  curl -sSL https://istio.io/downloadIstio | ISTIO_VERSION="$ISTIO_VERSION" TARGET_ARCH=x86_64 sh -
  install -m 0755 "istio-$ISTIO_VERSION/bin/istioctl" "$BIN/istioctl"
fi

if ! command -v k6 >/dev/null; then
  K6=$(curl -s https://api.github.com/repos/grafana/k6/releases/latest | jq -r .tag_name)
  curl -sSL "https://github.com/grafana/k6/releases/download/$K6/k6-$K6-linux-amd64.tar.gz" | tar xz
  install -m 0755 "k6-$K6-linux-amd64/k6" "$BIN/k6"
fi

if ! "$BIN/helm" version --short 2>/dev/null | grep -q "$HELM_VERSION"; then
  curl -sSLO "https://get.helm.sh/helm-$HELM_VERSION-linux-amd64.tar.gz"
  curl -sSLO "https://get.helm.sh/helm-$HELM_VERSION-linux-amd64.tar.gz.sha256sum"
  sha256sum --check "helm-$HELM_VERSION-linux-amd64.tar.gz.sha256sum"
  tar xzf "helm-$HELM_VERSION-linux-amd64.tar.gz" && install -m 0755 linux-amd64/helm "$BIN/helm"
fi

echo "== Versiones"
"$BIN/kubectl" version --client | head -1
"$BIN/istioctl" version --remote=false
"$BIN/k6" version
"$BIN/helm" version --short
case ":$PATH:" in *":$BIN:"*) ;; *) echo "Agregue $BIN al PATH: echo 'export PATH=\$HOME/.local/bin:\$PATH' >> ~/.bashrc";; esac
