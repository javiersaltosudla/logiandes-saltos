#!/usr/bin/env bash
# Demostracion de la SAGA con tres pedidos (Paso 4). Se ejecuta en WSL.
#   1) camino feliz -> CONFIRMADO   2) cliente sin cupo -> CANCELADO sin compensacion
#   3) destino Galapagos (sin cobertura) -> COMPENSANDO -> LiberarCupo -> CANCELADO
set -euo pipefail
crear() { ssh logiandes-app-1 "curl -s -X POST localhost:8000/pedidos -H 'Content-Type: application/json' -d '$1'" | jq -r .pedido_id; }
P1=$(crear '{"cliente":"CLI-0001","destino":"Loja","total":120.50}')
P2=$(crear '{"cliente":"CLI-RIESGO-01","destino":"Quito","total":80}')
P3=$(crear '{"cliente":"CLI-0002","destino":"Galapagos","total":210}')
echo "Pedidos creados: feliz=$P1 sin_cupo=$P2 sin_cobertura=$P3"; sleep 5
for p in $P1 $P2 $P3; do
  echo "== Pedido $p"; ssh logiandes-app-1 "curl -s localhost:8000/pedidos/$p" | jq '{pedido_id, cliente, destino, estado, motivo, saga, vehiculo, transiciones}'
done
