#!/usr/bin/env bash
# Prueba de no perdida bajo carga con fallas (Paso 5). Se ejecuta en WSL con todo desplegado.
# Linea de tiempo (segundos desde el inicio de la carga de 50 pedidos/s durante 300 s):
#    60 s  detener los DOS consumidores de facturacion   (detenidos 75 s)
#   135 s  volver a iniciarlos
#   165 s  detener el nodo RabbitMQ mq2                   (detenido 60 s)
#   225 s  volver a iniciarlo; el nodo se reincorpora y las colas recuperan sus 3 miembros
#   300 s  fin de la carga; luego se espera a que las colas y los outbox queden vacios
# Cada paso se programa contra el reloj de la carga (funcion hasta), asi los retrasos de ssh no desplazan la linea de tiempo.
# Evidencias en services/evidencias/: tiempos, carga.csv/.log y fotos de las colas.
set -uo pipefail
RAIZ="$(cd "$(dirname "$0")/../.." && pwd)"
EV="$RAIZ/services/evidencias"; mkdir -p "$EV"
TASA="${TASA:-50}"; DURACION="${DURACION:-300}"
APP2='cd /opt/logiandes-services/compose && docker compose --profile app2'
MQ='docker compose -f /opt/logiandes-mq/compose/docker-compose.yml'
CTL="$MQ exec -T rabbitmq rabbitmqctl"
T="$EV/fallas-tiempos.txt"
marca() { echo "$(date -u +%T) t=$(( $(date +%s) - INICIO ))s  $*" | tee -a "$T"; }
hasta() { local r=$(( INICIO + $1 - $(date +%s) )); [ "$r" -gt 0 ] && sleep "$r"; }
colas() { ssh "logiandes-$1" "$CTL list_queues -p logiandes --formatter pretty_table name type leader members online messages_ready messages_unacknowledged" \
            | grep -v '\.reintento\.' > "$EV/$2"; }

: > "$T"
# Con ';' solo nohup queda en segundo plano y ssh regresa de inmediato. Con 'cd ... && nohup ... &'
# se iba a segundo plano toda la lista y ssh esperaba los 300 s de la carga antes de seguir.
ssh logiandes-app-1 "cd /opt/logiandes-services/scripts || exit 1; nohup python3 carga.py --tasa $TASA --duracion $DURACION --salida /tmp/carga.csv < /dev/null > /tmp/carga.log 2>&1 &"
INICIO=$(date +%s); sleep 3
if ! ssh logiandes-app-1 'pgrep -f "[c]arga.py" >/dev/null'; then
  echo "ERROR: la carga no esta corriendo en app-1:"; ssh logiandes-app-1 'cat /tmp/carga.log'; exit 1
fi
marca "INICIO de la carga: $TASA pedidos/s durante $DURACION s (app-1: $(ssh logiandes-app-1 'head -n 1 /tmp/carga.log'))"

hasta 60;  marca "FALLA 1: se detienen los consumidores de facturacion"; ssh logiandes-app-2 "$APP2 stop facturacion" 2>&1 | tail -2
hasta 120; colas mq1 colas-durante-falla-consumidor.txt; marca "foto de las colas con facturacion detenido (q.facturacion acumula)"
hasta 135; ssh logiandes-app-2 "$APP2 start facturacion" 2>&1 | tail -2; marca "RECUPERACION 1: consumidores de facturacion iniciados"
hasta 165; marca "FALLA 2: se detiene el nodo RabbitMQ mq2"; ssh logiandes-mq2 "$MQ stop rabbitmq" 2>&1 | tail -1
hasta 185; ssh logiandes-mq1 "$CTL cluster_status" > "$EV/cluster-durante-falla-nodo.txt" 2>&1
           colas mq1 colas-durante-falla-nodo.txt; marca "foto del cluster y las colas con mq2 detenido (miembros online 2/3)"
hasta 225; ssh logiandes-mq2 "$MQ start rabbitmq" 2>&1 | tail -1; marca "RECUPERACION 2: nodo mq2 iniciado"
hasta 270; colas mq1 colas-despues-falla-nodo.txt; marca "foto de las colas con mq2 reincorporado"

while ssh logiandes-app-1 'pgrep -f "[c]arga.py" >/dev/null'; do sleep 5; done
marca "FIN de la carga: $(ssh logiandes-app-1 'tail -1 /tmp/carga.log')"

# Drenaje: espera hasta 10 minutos a que no queden mensajes listos ni sin confirmar en las colas de negocio.
for i in $(seq 1 120); do
  PEND=$(ssh logiandes-mq1 "$CTL list_queues -p logiandes -q name messages" | awk '$1 !~ /\.dlq$/ {s+=$2} END {print s+0}')
  [ "$PEND" = 0 ] && break; sleep 5
done
marca "DRENAJE terminado (mensajes en colas de negocio y de espera: $PEND)"
scp -q logiandes-app-1:/tmp/carga.csv logiandes-app-1:/tmp/carga.log "$EV/"
echo "Siguiente paso: services/scripts/verificar.sh services/evidencias/verificacion.txt"
