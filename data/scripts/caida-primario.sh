#!/usr/bin/env bash
# Provoca la caida ABRUPTA del primario actual del cluster (se ejecuta en WSL).
# Busca el lider con patronictl, anota T0 con el reloj del propio nodo (sincronizado por
# chrony con Amazon Time Sync) y mata Patroni y PostgreSQL con SIGKILL (equivale a kill -9).
# Uso: ./caida-primario.sh async-1
set -euo pipefail
EXP="${1:?Uso: $0 <experimento>}"
EV="$(cd "$(dirname "$0")/.." && pwd)/evidencias"
mkdir -p "$EV"

LIDER=""
for n in pg1 pg2 pg3; do
  if JSON=$(ssh -o ConnectTimeout=5 "logiandes-$n" "sudo -u postgres patronictl -c /etc/patroni/patroni.yml list -f json" 2>/dev/null); then
    LIDER=$(printf '%s' "$JSON" | python3 -c 'import sys, json
for m in json.load(sys.stdin):
    if m.get("Role") == "Leader":
        print(m.get("Member"))')
    [ -n "$LIDER" ] && break
  fi
done
[ -n "$LIDER" ] || { echo "No se encontro el lider del cluster."; exit 1; }

echo "Primario actual: $LIDER. Se provoca la caida en 3 segundos (Ctrl+C para cancelar)..."
sleep 3
T0=$(ssh "logiandes-$LIDER" 'date +%s.%N; sudo systemctl kill -s SIGKILL logiandes-patroni.service' | head -1)
T0_ISO=$(python3 -c "import datetime,sys; print(datetime.datetime.fromtimestamp(float(sys.argv[1]), datetime.timezone.utc).isoformat(timespec='milliseconds'))" "$T0")

echo "experimento=$EXP nodo=$LIDER t0_epoch=$T0 t0_utc=$T0_ISO" | tee -a "$EV/caidas.log"
echo
echo "En el nodo de aplicacion, cuando el generador vuelva a confirmar escrituras, ejecute:"
echo "  python3 analizar.py --experimento $EXP --modo <asincrono|sincrono> --t0 $T0"
echo "Para reincorporar el antiguo primario:  ssh logiandes-$LIDER 'sudo systemctl start logiandes-patroni'"
