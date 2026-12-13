#!/usr/bin/env bash
# Certificado TLS del borde (api.logiandes.local y auth.logiandes.local) firmado por la CA de
# laboratorio de la Tarea 3 (data/tls/ca.crt y ca.key, fuera de Git). Resultado en k8s/tls/
# (excluido de Git): borde.crt y borde.key. El navegador y curl confian en ca.crt.
set -euo pipefail
RAIZ="$(cd "$(dirname "$0")/../.." && pwd)"
CA_DIR="$RAIZ/data/tls"; OUT="$RAIZ/k8s/tls"; DIAS=365
[ -f "$CA_DIR/ca.key" ] || { echo "Falta la CA de laboratorio ($CA_DIR/ca.key)"; exit 1; }
if [ -f "$OUT/borde.crt" ]; then echo "Ya existe $OUT/borde.crt (borre la carpeta para regenerarlo)."; else
  mkdir -p "$OUT"; ext=$(mktemp)
  openssl ecparam -name prime256v1 -genkey -noout -out "$OUT/borde.key"
  printf 'basicConstraints=CA:FALSE\nkeyUsage=digitalSignature,keyAgreement\nextendedKeyUsage=serverAuth\nsubjectAltName=DNS:api.logiandes.local,DNS:auth.logiandes.local\n' > "$ext"
  openssl req -new -key "$OUT/borde.key" -subj "/CN=api.logiandes.local" -out "$OUT/borde.csr"
  openssl x509 -req -in "$OUT/borde.csr" -CA "$CA_DIR/ca.crt" -CAkey "$CA_DIR/ca.key" -CAcreateserial \
    -days "$DIAS" -sha256 -extfile "$ext" -out "$OUT/borde.crt"
  rm -f "$OUT/borde.csr" "$ext" "$CA_DIR/ca.srl"; chmod 600 "$OUT/borde.key"
fi
openssl x509 -in "$OUT/borde.crt" -noout -subject -issuer -enddate -ext subjectAltName
openssl verify -CAfile "$CA_DIR/ca.crt" "$OUT/borde.crt"
