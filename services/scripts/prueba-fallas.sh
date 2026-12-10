#!/usr/bin/env bash
# Prueba de no perdida bajo carga con fallas (Paso 5). Se ejecuta en WSL con todo desplegado.
# Linea de tiempo (segundos desde el inicio de la carga de 50 pedidos/s durante 300 s):
#    60 s  detener los DOS consumidores de facturacion   (detenidos 75 s)
#   135 s  volver a iniciarlos
#   165 s  detener el nodo RabbitMQ mq2                   (detenido 60 s)
#   225 s  volver a iniciarlo; el nodo se reincorpora y las colas recuperan sus 3 miembros
#   300 s  fin de la carga; luego se espera a que las colas y los outbox queden vacios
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
colas() { ssh "logiandes-$1" "$CTL list_queues -p logiandes name type leader members online messages_ready messages_unacknowledged" \
            | grep -v '\.reintento\.' > "$EV/$2"; }

: > "$T"
ssh logiandes-app-1 "cd /opt/logiandes-services/scripts && nohup python3 carga.py --tasa $TASA --duracion $DURACION --salida /tmp/carga.csv < /dev/null > /tmp/carga.log 2>&1 &"
INICIO=$(date +%s); marca "INICIO de la carga: $TASA pedidos/s durante $DURACION s"

sleep 60;  marca "FALLA 1: se detienen los consumidores de facturacion"; ssh logiandes-app-2 "$APP2 stop facturacion" 2>&1 | tail -2
sleep 60;  colas mq1 colas-durante-falla-consumidor.txt; marca "foto de las colas con facturacion detenido (q.facturacion acumula)"
sleep 15;  ssh logiandes-app-2 "$APP2 start facturacion" 2>&1 | tail -2; marca "RECUPERACION 1: consumidores de facturacion iniciados"
sleep 30;  marca "FALLA 2: se detiene el nodo RabbitMQ mq2"; ssh logiandes-mq2 "$MQ stop rabbitmq" 2>&1 | tail -1
sleep 20;  ssh logiandes-mq1 "$CTL cluster_status" > "$EV/cluster-durante-falla-nodo.txt" 2>&1
           colas mq1 colas-durante-falla-nodo.txt; marca "foto del cluster y las colas con mq2 detenido (miembros online 2/3)"
sleep 40;  ssh logiandes-mq2 "$MQ start rabbitmq" 2>&1 | tail -1; marca "RECUPERACION 2: nodo mq2 iniciado"
sleep 45;  colas mq1 colas-despues-falla-nodo.txt; marca "foto de las colas con mq2 reincorporado"

while ssh logiandes-app-1 'pgrep -f carga.py >/dev/null'; do sleep 5; done
marca "FIN de la carga: $(ssh logiandes-app-1 'tail -1 /tmp/carga.log')"

# Drenaje: espera hasta 10 minutos a que no queden mensajes listos ni sin confirmar en las colas de negocio.
for i in $(seq 1 120); do
  PEND=$(ssh logiandes-mq1 "$CTL list_queues -p logiandes -q name messages" | awk '$1 !~ /\.dlq$/ {s+=$2} END {print s+0}')
  [ "$PEND" = 0 ] && break; sleep 5
done
marca "DRENAJE terminado (mensajes en colas de negocio y de espera: $PEND)"
scp -q logiandes-app-1:/tmp/carga.csv logiandes-app-1:/tmp/carga.log "$EV/"
echo "Siguiente paso: services/scripts/verificar.sh services/evidencias/verificacion.txt"
