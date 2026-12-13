#!/usr/bin/env bash
# Paso 2: evidencia de que TODOS los servicios estan en la malla con mTLS estricto.
#   - cada pod de logiandes con su contenedor istio-proxy y su cuenta de servicio propia;
#   - proxies sincronizados con istiod;
#   - identidad SPIFFE y vigencia del certificado de cada servicio (emitido y rotado por istiod);
#   - politicas aplicadas (PeerAuthentication, RequestAuthentication, AuthorizationPolicy).
# Resultado en k8s/evidencias/02-malla.txt
set -uo pipefail
source "$(dirname "$0")/comun.sh"
{
  echo "== Pods de logiandes (contenedores, cuenta de servicio, estado)"
  kubectl -n logiandes get pods -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.serviceAccountName}{"\t"}{range .spec.initContainers[*]}{.name}{","}{end}{range .spec.containers[*]}{.name}{","}{end}{"\t"}{.status.phase}{"\n"}{end}' \
    | sed 's/istio-init,//' | column -t
  echo; echo "== Pods del borde"; kubectl -n borde get pods -o wide | cut -c1-110
  echo; echo "== Sincronizacion de los proxies con istiod"; istioctl proxy-status 2>/dev/null | cut -c1-140
  echo; echo "== Identidad SPIFFE y vigencia del certificado de cada servicio (SVID X.509)"
  for d in $(kubectl -n logiandes get deploy -o jsonpath='{.items[*].metadata.name}'); do
    pod=$(kubectl -n logiandes get pod -l app="$d" -o jsonpath='{.items[0].metadata.name}')
    istioctl proxy-config secret "$pod" -n logiandes -o json 2>/dev/null \
      | jq -r '[.dynamicActiveSecrets[] | select(.name=="default")][0].secret.tlsCertificate.certificateChain.inlineBytes' \
      | base64 -d 2>/dev/null | openssl x509 -noout -ext subjectAltName -startdate -enddate 2>/dev/null \
      | tr '\n' ' ' | sed "s/^/$d: /; s/X509v3 Subject Alternative Name: *//"; echo
  done
  echo; echo "== Politicas de seguridad de Istio"
  kubectl get peerauthentication,requestauthentication,authorizationpolicy -A
  echo; echo "== Analisis de configuracion (istioctl analyze)"; istioctl analyze -n logiandes 2>&1 | tail -n 5
} | tee "$EV/02-malla.txt"
