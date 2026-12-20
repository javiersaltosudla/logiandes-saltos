#!/usr/bin/env bash
# Proyecto Final, Componente 4: RPO de negocio. Comprueba que TODOS los pedidos que la API confirmo con
# 201 durante el experimento existen en svc_pedidos del primario ACTUAL (despues de un failover, el
# nuevo primario debe tenerlos: replicacion sincrona por quorum de la Tarea 3).
# Uso: chaos/verificar-pedidos.sh <archivo .confirmados>
set -euo pipefail
ARCH="${1:?Uso: $0 <sonda.csv.confirmados>}"
L=""
for n in pg1 pg2 pg3; do
  L=$(ssh -o ConnectTimeout=5 "logiandes-$n" "sudo -u postgres patronictl -c /etc/patroni/patroni.yml list -f json" 2>/dev/null \
      | python3 -c 'import sys, json; print(next((m["Member"] for m in json.load(sys.stdin) if m.get("Role") == "Leader"), ""))') || true
  [ -n "$L" ] && break
done
[ -n "$L" ] || { echo "No se encontro el primario."; exit 1; }
N=$(grep -c . "$ARCH" || true)
IDS=$(grep . "$ARCH" | paste -sd, -)
[ -n "$IDS" ] || { echo "Sin pedidos confirmados en $ARCH"; exit 1; }
EN_BASE=$(echo "SELECT count(*) FROM pedidos WHERE id IN ($IDS)" | ssh "logiandes-$L" "sudo -u postgres psql -XAtq -d svc_pedidos -f -")
echo "primario_actual              $L"
echo "pedidos_confirmados_201      $N"
echo "presentes_en_svc_pedidos     $EN_BASE"
echo "pedidos_confirmados_perdidos $((N - EN_BASE))   $([ "$N" = "$EN_BASE" ] && echo OK || echo REVISAR)"
