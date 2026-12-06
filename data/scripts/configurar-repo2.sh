#!/bin/bash
# Agrega el repositorio 2 de pgBackRest (bucket pg-backups del almacenamiento S3 compatible
# de la Tarea 4) a un nodo de la capa de datos. Los secretos se ingresan por teclado: no van
# en user_data, en el estado de OpenTofu ni en Git.
# Uso:
#   sudo logiandes-configurar-repo2.sh respaldo       (pg1, pg2, pg3: cuenta svc-pgbackrest)
#   sudo logiandes-configurar-repo2.sh restauracion   (pgrestore: cuenta svc-pgrestore, solo lectura)
#   sudo logiandes-configurar-repo2.sh quitar         (desactiva el repo2, p. ej. antes de apagar el almacenamiento)
# Dos capas de cifrado:
#   - Cliente (pgBackRest): repo2-cipher-type=aes-256-cbc con una clave propia del repo2.
#   - Servidor (almacenamiento): SSE-KMS con clave-respaldos (KES + OpenBao), por defecto del bucket.
set -euo pipefail
MODO="${1:?Uso: $0 respaldo|restauracion|quitar}"
CONF=/etc/pgbackrest/conf.d/repo2.conf
ENDPOINT="${REPO2_ENDPOINT:-10.0.22.30}"
REPO_PATH="${REPO2_PATH:-/logiandes/dev-t4}"

if [ "$MODO" = quitar ]; then rm -f "$CONF"; echo "repo2 desactivado en $(hostname)."; exit 0; fi
case "$MODO" in
  respaldo)     CUENTA=svc-pgbackrest ;;
  restauracion) CUENTA=svc-pgrestore ;;
  *) echo "Modo desconocido: $MODO"; exit 2 ;;
esac
read -rsp "Clave secreta de la cuenta ${CUENTA}: " SECRETO; echo
read -rsp "Clave de cifrado del repo2 (REPO2_CIPHER_PASS): " CIFRADO; echo

umask 077
cat > "$CONF" <<CFG
# repo2: almacenamiento de objetos S3 compatible (PGSTY Silo, fork de MinIO) - Tarea 4
[global]
repo2-type=s3
repo2-s3-bucket=pg-backups
repo2-s3-endpoint=${ENDPOINT}
repo2-storage-port=9000
repo2-s3-region=us-east-1
repo2-s3-uri-style=path
repo2-storage-ca-file=/etc/postgresql-tls/ca.crt
repo2-storage-verify-tls=y
repo2-s3-key-type=shared
repo2-s3-key=${CUENTA}
repo2-s3-key-secret=${SECRETO}
repo2-path=${REPO_PATH}
repo2-cipher-type=aes-256-cbc
repo2-cipher-pass=${CIFRADO}
repo2-retention-full-type=count
repo2-retention-full=2
# La cuenta de respaldo no puede borrar: la expiracion del repo2 la ejecuta otra cuenta
# (logiandes-expirar-repo2.sh) y la del repo1 la ejecuta logiandes-respaldo.sh de forma explicita.
expire-auto=n
CFG
chown postgres:postgres "$CONF"; chmod 600 "$CONF"
unset SECRETO CIFRADO
echo "repo2 configurado en $(hostname) con la cuenta ${CUENTA}."
sudo -u postgres pgbackrest --stanza=logiandes --repo=2 info || true
