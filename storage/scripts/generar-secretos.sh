#!/usr/bin/env bash
# Genera los secretos del almacenamiento EN LA VM (no viajan por user_data ni quedan en Git):
#   compose/.env            -> credenciales del administrador, API key de KES para los nodos
#   secretos/servicios.env  -> claves de las cuentas por servicio y clave del repo2 de pgBackRest
# Ambos con permisos 600. Copie una copia a WSL y a su gestor de contrasenas.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
if [ -f compose/.env ] && ! grep -q '<generado' compose/.env; then
  echo "compose/.env ya existe; no se regenera."; exit 0
fi
cp compose/.env.example compose/.env
# shellcheck disable=SC1091
source <(grep -E '^[A-Z_]+_IMAGE=' compose/.env)
aleatorio() { openssl rand -hex "$1"; }

# API key de KES para los nodos Silo y su identidad (hash publico que va en la politica de KES)
API_KEY=$(docker run --rm "$KES_IMAGE" identity new 2>&1 | grep -oE 'kes:v1:[A-Za-z0-9+/=]+' | head -n1)
IDENTIDAD=$(docker run --rm "$KES_IMAGE" identity of "$API_KEY" 2>&1 | grep -oE '[0-9a-f]{64}' | head -n1)
if [ -z "$API_KEY" ] || [ -z "$IDENTIDAD" ]; then echo "ERROR: no se pudo generar la API key de KES"; exit 1; fi

sed -i \
  -e "s#^MINIO_ROOT_USER=.*#MINIO_ROOT_USER=admin-logiandes#" \
  -e "s#^MINIO_ROOT_PASSWORD=.*#MINIO_ROOT_PASSWORD=$(aleatorio 24)#" \
  -e "s#^KES_API_KEY_MINIO=.*#KES_API_KEY_MINIO=${API_KEY}#" \
  -e "s#^MINIO_KES_IDENTITY=.*#MINIO_KES_IDENTITY=${IDENTIDAD}#" \
  compose/.env

mkdir -p secretos datos/openbao datos/openbao-logs
cat > secretos/servicios.env <<ENV
# Cuentas por servicio del almacenamiento (usuario = access key; secreto = secret key)
SVC_PGBACKREST_SECRET=$(aleatorio 20)
SVC_PGBACKREST_EXPIRE_SECRET=$(aleatorio 20)
SVC_PGRESTORE_SECRET=$(aleatorio 20)
SVC_DOCUMENTOS_SECRET=$(aleatorio 20)
SVC_EVIDENCIAS_SECRET=$(aleatorio 20)
AUDITORIA_SECRET=$(aleatorio 20)
# Clave de cifrado del cliente para el repo2 de pgBackRest (distinta de la del repo1)
REPO2_CIPHER_PASS=$(aleatorio 32)
ENV
chmod 600 compose/.env secretos/servicios.env

# La clave privada de OpenBao debe poder leerla el usuario "openbao" del contenedor (KES usa el
# UID 1000, que coincide con deploy; Silo y HAProxy no necesitan cambios).
BAO_UID=$(docker run --rm --entrypoint id "$OPENBAO_IMAGE" -u openbao)
BAO_GID=$(docker run --rm --entrypoint id "$OPENBAO_IMAGE" -g openbao)
sudo chown "${BAO_UID}:${BAO_GID}" tls/openbao/openbao.key
sudo chmod 400 tls/openbao/openbao.key
# La imagen de OpenBao corre sin privilegios: sus carpetas de datos y de auditoria deben ser
# suyas, o el entrypoint falla con "chown: /openbao/logs: Permission denied" y se reinicia en bucle.
sudo chown -R "${BAO_UID}:${BAO_GID}" datos/openbao datos/openbao-logs
echo "Secretos generados: compose/.env y secretos/servicios.env (permisos 600)."
echo "Identidad de KES para los nodos (publica): ${IDENTIDAD}"
