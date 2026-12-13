#!/usr/bin/env bash
# Crea (o actualiza) los secretos de Kubernetes desde ~/.logiandes-servicios.env y la CA de
# laboratorio. Nada de esto se guarda en Git. k3s los cifra en reposo (--secrets-encryption).
#   logiandes/logiandes-servicios  contrasenas de PostgreSQL y RabbitMQ por servicio
#   logiandes/logiandes-ca, identidad/logiandes-ca  CA de laboratorio (validar PostgreSQL y RabbitMQ)
#   identidad/keycloak             base de Keycloak y administrador temporal
#   borde/borde-tls                certificado TLS del borde
set -euo pipefail
source "$(dirname "$0")/comun.sh"
: "${PG_PASS_KEYCLOAK:?Ejecute k8s/scripts/generar-secretos-t6.sh y source ~/.logiandes-servicios.env}"
aplicar() { kubectl apply -f - >/dev/null; }

args=()
for s in PEDIDOS CREDITO DESPACHO RASTREO FACTURACION NOTIFICACIONES; do
  for p in PG_PASS MQ_PASS; do v="${p}_${s}"; args+=(--from-literal="$v=${!v:?Falta $v}"); done
done
kubectl -n logiandes create secret generic logiandes-servicios "${args[@]}" --dry-run=client -o yaml | aplicar
for ns in logiandes identidad; do
  kubectl -n "$ns" create secret generic logiandes-ca --from-file=ca.crt="$CA" --dry-run=client -o yaml | aplicar
done
kubectl -n identidad create secret generic keycloak --from-literal=PG_PASS_KEYCLOAK="$PG_PASS_KEYCLOAK" \
  --from-literal=KC_ADMIN_PASSWORD="$KC_ADMIN_PASSWORD" --dry-run=client -o yaml | aplicar
kubectl -n borde create secret tls borde-tls --cert="$K8S/tls/borde.crt" --key="$K8S/tls/borde.key" \
  --dry-run=client -o yaml | aplicar
kubectl -n logiandes get secret logiandes-servicios logiandes-ca
kubectl -n identidad get secret logiandes-ca keycloak
kubectl -n borde get secret borde-tls
