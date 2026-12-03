#!/usr/bin/env bash
# Genera una CA de laboratorio y un certificado de servidor para PostgreSQL (se ejecuta en WSL).
# Los archivos quedan en data/tls/, carpeta excluida de Git por .gitignore.
# Las IP deben coincidir con las de envs/dev/main.tf (nodos, HAProxy y nodo de restauracion).
set -euo pipefail
DIR="$(cd "$(dirname "$0")/.." && pwd)/tls"
mkdir -p "$DIR"
cd "$DIR"
if [ -f server.crt ]; then echo "Ya existen certificados en $DIR (borrelos para regenerarlos)."; exit 0; fi

openssl ecparam -name prime256v1 -genkey -noout -out ca.key
openssl req -x509 -new -key ca.key -sha256 -days 365 -subj "/CN=LogiAndes CA de laboratorio" -out ca.crt

openssl ecparam -name prime256v1 -genkey -noout -out server.key
cat > server.ext <<'EXT'
basicConstraints=CA:FALSE
keyUsage=digitalSignature,keyAgreement
extendedKeyUsage=serverAuth
subjectAltName=IP:10.0.21.10,IP:10.0.21.11,IP:10.0.22.12,IP:10.0.21.13,IP:10.0.22.20,IP:127.0.0.1,DNS:localhost
EXT
openssl req -new -key server.key -subj "/CN=logiandes-postgresql" -out server.csr
openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 365 -sha256 \
  -extfile server.ext -out server.crt
chmod 600 ./*.key
rm -f server.csr server.ext ca.srl
openssl x509 -in server.crt -noout -subject -issuer -enddate -ext subjectAltName
echo "Certificados creados en $DIR"
