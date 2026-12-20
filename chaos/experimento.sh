#!/usr/bin/env bash
# Proyecto Final, Componente 4: ejecuta UN experimento de resiliencia de principio a fin y guarda la
# evidencia en chaos/evidencias/<experimento>-<fecha>/.
#   chaos/experimento.sh nodo        # 1. vaciado (drain) del nodo k8s2 con carga
#   chaos/experimento.sh primario    # 2. kill -9 del primario de PostgreSQL (Patroni)
#   chaos/experimento.sh consumidor  # 3. consumidor de facturacion detenido 5 min + pod eliminado al reanudar
#   chaos/experimento.sh latencia    # 4. (opcional) +3 s de demora en el 50 % de las llamadas a facturacion
# Requisitos: tunel abierto (make tunel), ~/.logiandes-servicios.env cargado, app-1 preparado
# (load/preparar-generador.sh). La CARGA MODERADA se lanza aparte, en otra terminal y ANTES:
#   load/ejecutar.sh moderada exp-<experimento>       (50 pedidos/s durante 12 min)
# y el tablero "LogiAndes - Operacion" debe estar a la vista (es parte de la evidencia).
# Linea de tiempo: 60 s de linea base -> falla (T0) -> observacion -> recuperacion -> verificacion.
set -uo pipefail
source "$(dirname "$0")/../k8s/scripts/comun.sh"
EXP="${1:?Uso: $0 nodo|primario|consumidor|latencia}"
: "${KC_SECRET_FARMASUR:?Cargue ~/.logiandes-servicios.env}"
case "$EXP" in nodo) DUR=540;; primario) DUR=360;; consumidor) DUR=600;; latencia) DUR=360;;
  *) echo "Experimento desconocido: $EXP"; exit 1;; esac
NODO="${NODO:-k8s2}"
ID="$EXP-$(date -u +%Y%m%dT%H%M%SZ)"; EV="$RAIZ/chaos/evidencias/$ID"; mkdir -p "$EV"
REMOTO="/opt/logiandes-carga/resultados/sonda-$ID.csv"
LOG="$EV/linea-de-tiempo.txt"
hito() { echo "$(date -u +%FT%T.%3NZ) $*" | tee -a "$LOG"; }
# T0 se toma con el reloj de app-1 (sincronizado con Amazon Time Sync), el mismo que marca cada fila de la
# sonda. El reloj de WSL puede desviarse varios segundos y falsearia la medicion.
t0_app() { ssh logiandes-app-1 'date +%s.%N'; }
lider() {
  for n in pg1 pg2 pg3; do
    ssh -o ConnectTimeout=5 "logiandes-$n" "sudo -u postgres patronictl -c /etc/patroni/patroni.yml list -f json" 2>/dev/null \
      | python3 -c 'import sys, json; print(next((m["Member"] for m in json.load(sys.stdin) if m.get("Role") == "Leader"), ""))' \
      && return 0
  done
}
primarios_activos() {   # cuantos nodos aceptan escrituras (debe ser exactamente 1: sin cerebro dividido)
  local c=0
  for n in pg1 pg2 pg3; do
    r=$(ssh -o ConnectTimeout=5 "logiandes-$n" "sudo -u postgres psql -XAtq -c 'SELECT NOT pg_is_in_recovery()'" 2>/dev/null)
    [ "$r" = t ] && c=$((c + 1)) && echo "  escribible: $n" >> "$LOG"
  done
  echo "$c"
}

scp -q "$RAIZ/chaos/sonda.py" logiandes-app-1:/opt/logiandes-carga/sonda.py
kubectl get nodes -o wide > "$EV/nodos-antes.txt"
kubectl get pods -A -o wide > "$EV/pods-antes.txt"
EXTRA=""; [ "$EXP" = latencia ] && EXTRA="--factura"
[ "$EXP" = latencia ] && kubectl apply -f "$RAIZ/chaos/latencia/proteccion.yaml"

hito "Inicio de la sonda en app-1 ($DUR s, 5 pedidos/s)"
ssh logiandes-app-1 "python3 /opt/logiandes-carga/sonda.py --experimento $EXP --duracion $DUR $EXTRA --salida $REMOTO" \
  <<< "$KC_SECRET_FARMASUR" & SONDA=$!
sleep 60
hito "Fin de la linea base"

case "$EXP" in
nodo)
  # DNS del cluster con 2 replicas: si su unica replica estuviera en el nodo vaciado, habria segundos sin DNS.
  kubectl -n kube-system scale deploy coredns --replicas=2 >/dev/null
  kubectl -n kube-system rollout status deploy/coredns --timeout=90s >/dev/null
  kubectl get pdb -A > "$EV/pdb-antes.txt"
  T0=$(t0_app); hito "T0: kubectl drain $NODO (respeta los PodDisruptionBudget)"
  kubectl drain "$NODO" --ignore-daemonsets --delete-emptydir-data --timeout=6m 2>&1 | tee "$EV/drain.txt"
  hito "Drain terminado"
  kubectl get pods -A -o wide > "$EV/pods-durante.txt"
  kubectl get pdb -A > "$EV/pdb.txt"
  sleep 180
  hito "kubectl uncordon $NODO"; kubectl uncordon "$NODO"
  ;;
primario)
  L=$(lider); [ -n "$L" ] || { echo "Sin lider"; exit 1; }
  ssh "logiandes-$L" "sudo -u postgres patronictl -c /etc/patroni/patroni.yml list" > "$EV/patroni-antes.txt"
  T0=$(ssh "logiandes-$L" 'date +%s.%N; sudo systemctl kill -s SIGKILL logiandes-patroni.service' | head -1)
  hito "T0: kill -9 de Patroni y PostgreSQL en el primario $L"
  NUEVO=""
  for i in $(seq 1 60); do
    sleep 2; NUEVO=$(lider)
    [ -n "$NUEVO" ] && [ "$NUEVO" != "$L" ] && break
  done
  hito "Nuevo primario: ${NUEVO:-NINGUNO} (failover del cluster: $(python3 -c "import time; print(round(time.time() - $T0, 1))") s aprox.)"
  hito "Nodos que aceptan escrituras (cerebro dividido si > 1): $(primarios_activos)"
  sleep 60
  hito "Reincorporacion del antiguo primario $L"
  ssh "logiandes-$L" 'sudo systemctl start logiandes-patroni'
  sleep 40
  ssh "logiandes-$NUEVO" "sudo -u postgres patronictl -c /etc/patroni/patroni.yml list" | tee "$EV/patroni-despues.txt"
  hito "Nodos que aceptan escrituras tras reincorporar: $(primarios_activos)"
  ;;
consumidor)
  T0=$(t0_app); hito "T0: consumidor de facturacion detenido (KEDA en pausa con 0 replicas)"
  kubectl -n logiandes annotate scaledobject facturacion autoscaling.keda.sh/paused-replicas="0" --overwrite
  sleep 300
  kubectl -n logiandes get scaledobject facturacion -o wide > "$EV/scaledobject-pausado.txt"
  hito "Reanudacion del consumidor (se retira la pausa)"
  kubectl -n logiandes annotate scaledobject facturacion autoscaling.keda.sh/paused-replicas-
  for i in $(seq 1 36); do
    [ "$(kubectl -n logiandes get deploy facturacion -o jsonpath='{.status.readyReplicas}')" -ge 1 ] 2>/dev/null && break
    sleep 5
  done
  hito "Consumidor de nuevo en marcha: $(kubectl -n logiandes get deploy facturacion -o jsonpath='{.status.readyReplicas}') replicas listas"
  sleep 20
  P=$(kubectl -n logiandes get pods -l app=facturacion -o name | head -1)
  hito "Eliminacion forzada de $P en pleno drenaje (mensajes en vuelo: se reentregan)"
  kubectl -n logiandes delete "$P" --grace-period=0 --force
  ;;
latencia)
  T0=$(t0_app); hito "T0: +3 s de demora en el 50 % de las llamadas a facturacion (timeout de la malla 1 s)"
  kubectl apply -f "$RAIZ/chaos/latencia/falla.yaml"
  sleep 180
  hito "Fin de la falla (se restablece solo la proteccion)"
  kubectl apply -f "$RAIZ/chaos/latencia/proteccion.yaml"
  ;;
esac

hito "Esperando el fin de la sonda..."
wait "$SONDA"
scp -q "logiandes-app-1:$REMOTO" "$EV/sonda.csv"
kubectl get pods -A -o wide > "$EV/pods-despues.txt"
python3 "$RAIZ/chaos/analizar.py" "$EV/sonda.csv" --t0 "$T0" | tee "$EV/resumen.txt"
"$RAIZ/chaos/verificar-pedidos.sh" "$EV/sonda.csv.confirmados" | tee -a "$EV/resumen.txt"
if [ "$EXP" = consumidor ]; then
  hito "Esperando que las colas de negocio queden vacias para verificar facturas = pedidos confirmados..."
  for i in $(seq 1 60); do
    N=$(ssh logiandes-mq1 'docker compose -f /opt/logiandes-mq/compose/docker-compose.yml exec -T rabbitmq rabbitmqctl list_queues -p logiandes -q name messages' \
        | awk '$1 ~ /^q\./ && $1 !~ /dlq$/ {s += $2} END {print s + 0}')
    [ "$N" = 0 ] && break; sleep 10
  done
  "$RAIZ/services/scripts/verificar.sh" "$EV/verificacion-facturas.txt"
fi
echo "T0 (epoch) = $T0" >> "$EV/resumen.txt"
hito "Evidencia en $EV. Ventana para Grafana: desde 2 min antes de T0 hasta ahora."
