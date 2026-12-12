#!/usr/bin/env bash
# Copia la carpeta services/ a app-1 y app-2, escribe su .env con las credenciales (permisos 600,
# fuera de Git) y levanta los contenedores. Se ejecuta en WSL desde la raiz del repositorio, con
# ~/.logiandes-servicios.env cargado.  Uso: services/scripts/desplegar-servicios.sh [app1|app2|todos]
set -euo pipefail
: "${MQ_PASS_PEDIDOS:?Cargue primero: source ~/.logiandes-servicios.env}"
RAIZ="$(cd "$(dirname "$0")/../.." && pwd)"
DESTINO=/opt/logiandes-services
QUE="${1:-todos}"

desplegar() {  # desplegar <host> <perfil> <variables...>
  local host=$1 perfil=$2; shift 2
  echo "== $host ($perfil)"
  tar -C "$RAIZ/services" --exclude evidencias --exclude __pycache__ -czf - . \
    | ssh "logiandes-$host" "tar -C $DESTINO -xzf - && mkdir -p $DESTINO/certs"
  scp -q "$RAIZ/data/tls/ca.crt" "logiandes-$host:$DESTINO/certs/ca.crt"
  { for v in "$@"; do echo "$v=${!v}"; done; } \
    | ssh "logiandes-$host" "umask 077 && cat > $DESTINO/compose/.env"
  ssh "logiandes-$host" "cd $DESTINO/compose && docker build -q -t logiandes/servicios:t5 .. && docker compose --profile $perfil up -d && docker compose --profile $perfil ps"
}

if [ "$QUE" = app1 ] || [ "$QUE" = todos ]; then
  desplegar app-1 app1 PG_PASS_PEDIDOS MQ_PASS_PEDIDOS PG_PASS_CREDITO MQ_PASS_CREDITO PG_PASS_DESPACHO MQ_PASS_DESPACHO
fi
if [ "$QUE" = app2 ] || [ "$QUE" = todos ]; then
  desplegar app-2 app2 PG_PASS_RASTREO MQ_PASS_RASTREO PG_PASS_FACTURACION MQ_PASS_FACTURACION \
    PG_PASS_NOTIFICACIONES MQ_PASS_NOTIFICACIONES
fi
