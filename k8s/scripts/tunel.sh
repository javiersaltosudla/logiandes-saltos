#!/usr/bin/env bash
# Tunel SSH a traves del bastion (dejelo abierto en una terminal aparte):
#   127.0.0.1:6443 -> API de Kubernetes del nodo k3s (kubectl, istioctl)
#   127.0.0.1:8443 -> borde HTTPS (NodePort 30443): api.logiandes.local y auth.logiandes.local
#   127.0.0.1:8081 queda libre para kubectl port-forward de la consola de Keycloak.
# En /etc/hosts de WSL (y en C:\Windows\System32\drivers\etc\hosts para el navegador):
#   127.0.0.1 api.logiandes.local auth.logiandes.local
exec ssh -N -o ServerAliveInterval=30 \
  -L 6443:10.0.11.50:6443 \
  -L 8443:10.0.11.50:30443 \
  logiandes-bastion
