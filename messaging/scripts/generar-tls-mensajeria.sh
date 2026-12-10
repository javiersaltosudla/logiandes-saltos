#!/usr/bin/env bash
# Emite un certificado TLS por nodo RabbitMQ con la CA de laboratorio de la Tarea 3
# (data/tls/ca.crt y ca.key, fuera de Git). Se ejecuta en WSL, desde la raiz del repositorio.
# Resultado en messaging/tls/<nodo>/ (excluido de Git): server.crt, server.key y ca.crt.
# Los servicios validan el certificado del broker contra ca.crt (por IP o por nombre).
set -euo pipefail
RAIZ="$(cd "$(dirname "$0")/../.." && pwd)"
CA_DIR="$RAIZ/data/tls"
OUT="$RAIZ/messaging/tls"
DIAS=365
declare -A NODOS=( [mq1]=10.0.21.40 [mq2]=10.0.22.40 [mq3]=10.0.21.41 )

if [ ! -f "$CA_DIR/ca.key" ]; then
  echo "No existe la CA de laboratorio; se crea con data/scripts/generar-tls.sh"
  "$RAIZ/data/scripts/generar-tls.sh"
fi

for nodo in mq1 mq2 mq3; do
  ip="${NODOS[$nodo]}"
  dir="$OUT/$nodo"
  if [ -f "$dir/server.crt" ]; then echo "Ya existe $dir/server.crt (borre la carpeta para regenerarlo)."; continue; fi
  mkdir -p "$dir"
  ext=$(mktemp)
  openssl ecparam -name prime256v1 -genkey -noout -out "$dir/server.key"
  printf 'basicConstraints=CA:FALSE\nkeyUsage=digitalSignature,keyAgreement\nextendedKeyUsage=serverAuth,clientAuth\nsubjectAltName=DNS:%s,DNS:%s.mensajeria.logiandes.local,DNS:localhost,IP:%s,IP:127.0.0.1\n' \
    "$nodo" "$nodo" "$ip" > "$ext"
  openssl req -new -key "$dir/server.key" -subj "/CN=$nodo.mensajeria.logiandes.local" -out "$dir/server.csr"
  openssl x509 -req -in "$dir/server.csr" -CA "$CA_DIR/ca.crt" -CAkey "$CA_DIR/ca.key" -CAcreateserial \
    -days "$DIAS" -sha256 -extfile "$ext" -out "$dir/server.crt"
  cp "$CA_DIR/ca.crt" "$dir/ca.crt"
  rm -f "$dir/server.csr" "$ext" "$CA_DIR/ca.srl"
  chmod 600 "$dir/server.key"
done

for nodo in mq1 mq2 mq3; do
  echo "== $nodo"
  openssl x509 -in "$OUT/$nodo/server.crt" -noout -subject -issuer -enddate -ext subjectAltName
  openssl verify -CAfile "$CA_DIR/ca.crt" "$OUT/$nodo/server.crt"
done
echo "Certificados creados en $OUT (fuera de Git)."
