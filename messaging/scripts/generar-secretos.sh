#!/usr/bin/env bash
# Crea UNA sola vez ~/.logiandes-servicios.env (permisos 600, fuera del repositorio) con:
#   - la cookie de Erlang del cluster RabbitMQ (secreto compartido entre los nodos);
#   - la contrasena del usuario administrador de RabbitMQ;
#   - una contrasena de RabbitMQ y una de PostgreSQL por servicio (minimo privilegio).
# Uso (WSL):  messaging/scripts/generar-secretos.sh && source ~/.logiandes-servicios.env
set -euo pipefail
ARCHIVO="$HOME/.logiandes-servicios.env"
if [ -f "$ARCHIVO" ]; then echo "Ya existe $ARCHIVO (no se sobrescribe)."; exit 0; fi
umask 077
{
  echo "# Secretos de la Tarea 5 (generados $(date -u +%FT%TZ)). NO subir a Git ni mostrar en capturas."
  echo "export MQ_ERLANG_COOKIE=$(openssl rand -hex 32)"
  echo "export MQ_ADMIN_PASSWORD=$(openssl rand -hex 20)"
  for s in PEDIDOS CREDITO DESPACHO RASTREO FACTURACION NOTIFICACIONES; do
    echo "export MQ_PASS_${s}=$(openssl rand -hex 20)"
    echo "export PG_PASS_${s}=$(openssl rand -hex 20)"
  done
} > "$ARCHIVO"
chmod 600 "$ARCHIVO"
echo "Creado $ARCHIVO. Copie su contenido al gestor de contrasenas y cargue las variables con:"
echo "  source $ARCHIVO"
