#!/usr/bin/env bash
# Emite los certificados TLS del almacenamiento con la CA de laboratorio de la Tarea 3
# (data/tls/ca.crt y ca.key, fuera de Git). Se ejecuta en WSL, desde la raiz del repositorio.
# Resultado en storage/tls/ (excluido de Git):
#   minio/public.crt, minio/private.key, minio/CAs/ca.crt  -> nodos Silo (y HAProxy, para chequeos)
#   kes/kes.crt, kes/kes.key, kes/ca.crt                     -> KES (ca.crt verifica a OpenBao)
#   openbao/openbao.crt, openbao/openbao.key, openbao/ca.crt -> OpenBao
# Ninguna clave privada se sube al repositorio (.gitignore: storage/tls/, *.key).
set -euo pipefail
RAIZ="$(cd "$(dirname "$0")/../.." && pwd)"
CA_DIR="$RAIZ/data/tls"
OUT="$RAIZ/storage/tls"
IP_ALMACENAMIENTO="${IP_ALMACENAMIENTO:-10.0.22.30}"
DIAS=365

if [ ! -f "$CA_DIR/ca.key" ]; then
  echo "No existe la CA de laboratorio; se crea con data/scripts/generar-tls.sh"
  "$RAIZ/data/scripts/generar-tls.sh"
fi
if [ -f "$OUT/minio/public.crt" ]; then
  echo "Ya existen certificados en $OUT (borre la carpeta para regenerarlos)."; exit 0
fi
mkdir -p "$OUT"/{minio/CAs,kes,openbao}

emitir() {  # emitir <archivo_crt> <archivo_key> <CN> <subjectAltName>
  local crt="$1" key="$2" cn="$3" san="$4" ext
  ext=$(mktemp)
  openssl ecparam -name prime256v1 -genkey -noout -out "$key"
  printf 'basicConstraints=CA:FALSE\nkeyUsage=digitalSignature,keyAgreement\nextendedKeyUsage=serverAuth,clientAuth\nsubjectAltName=%s\n' "$san" > "$ext"
  openssl req -new -key "$key" -subj "/CN=$cn" -out "$crt.csr"
  openssl x509 -req -in "$crt.csr" -CA "$CA_DIR/ca.crt" -CAkey "$CA_DIR/ca.key" -CAcreateserial \
    -days "$DIAS" -sha256 -extfile "$ext" -out "$crt"
  rm -f "$crt.csr" "$ext" "$CA_DIR/ca.srl"
  chmod 600 "$key"
}

# Un certificado para los cuatro nodos (nombres internos, nombre de servicio e IP de la VM).
emitir "$OUT/minio/public.crt" "$OUT/minio/private.key" "s3.datos.logiandes.local" \
  "DNS:minio1,DNS:minio2,DNS:minio3,DNS:minio4,DNS:s3.datos.logiandes.local,DNS:localhost,IP:${IP_ALMACENAMIENTO},IP:127.0.0.1"
emitir "$OUT/kes/kes.crt" "$OUT/kes/kes.key" "kes" "DNS:kes,DNS:localhost,IP:127.0.0.1"
emitir "$OUT/openbao/openbao.crt" "$OUT/openbao/openbao.key" "openbao" "DNS:openbao,DNS:localhost,IP:127.0.0.1"
for d in minio/CAs kes openbao; do cp "$CA_DIR/ca.crt" "$OUT/$d/ca.crt"; done

for c in minio/public.crt kes/kes.crt openbao/openbao.crt; do
  echo "== $c"
  openssl x509 -in "$OUT/$c" -noout -subject -issuer -enddate -ext subjectAltName
  openssl verify -CAfile "$CA_DIR/ca.crt" "$OUT/$c"
done
echo "Certificados creados en $OUT (fuera de Git)."
