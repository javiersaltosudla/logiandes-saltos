#!/usr/bin/env bash
# Verificacion de no perdida y no duplicacion (Paso 5, Tabla 1 del enunciado). Se ejecuta en WSL
# al terminar la prueba y cuando las colas de negocio estan vacias.
# Uso: services/scripts/verificar.sh [services/evidencias/verificacion.txt]
set -uo pipefail
SALIDA="${1:-/dev/stdout}"
L=$(ssh logiandes-pg1 'pgctl list -f json' | jq -r '.[] | select(.Role=="Leader") | .Member')
q() { echo "$2" | ssh "logiandes-$L" "sudo -u postgres psql -XAtq -d $1 -f -"; }

# --- Productores (outbox) ---
N=$(q svc_pedidos "SELECT count(*) FROM pedidos")
CREADOS=$(q svc_pedidos "SELECT count(*) FROM outbox WHERE tipo='PedidoCreado' AND enviado_en IS NOT NULL")
PEND=0; for b in svc_pedidos svc_credito svc_despacho; do PEND=$((PEND + $(q $b "SELECT count(*) FROM outbox WHERE enviado_en IS NULL"))); done
env_tipo() { q "$1" "SELECT count(*) FROM outbox WHERE enviado_en IS NOT NULL AND tipo IN ($2)"; }
E_CONF=$(env_tipo svc_pedidos "'PedidoConfirmado'"); E_CANC=$(env_tipo svc_pedidos "'PedidoCancelado'")
E_RES=$(env_tipo svc_pedidos "'ReservarCupo'"); E_LIB=$(env_tipo svc_pedidos "'LiberarCupo'"); E_ASIG=$(env_tipo svc_pedidos "'AsignarVehiculo'")
E_CRED=$(env_tipo svc_credito "'CupoReservado','CupoRechazado','CupoLiberado'")
E_DESP=$(env_tipo svc_despacho "'VehiculoAsignado','VehiculoNoDisponible'"); E_VA=$(env_tipo svc_despacho "'VehiculoAsignado'")

# --- Consumidores: procesados (message_id unicos) y duplicados descartados ---
proc() { q "$1" "SELECT count(*) FROM mensajes_procesados"; }
dups() { q "$1" "SELECT count(*) FROM duplicados"; }
DLQ=$(ssh logiandes-mq1 'docker compose -f /opt/logiandes-mq/compose/docker-compose.yml exec -T rabbitmq rabbitmqctl list_queues -p logiandes -q name messages' | awk '$1 ~ /\.dlq$/')
dlq() { echo "$DLQ" | awk -v c="$1.dlq" '$1==c {print $2}'; }

FACT=$(q svc_facturacion "SELECT count(*) FROM facturas")
FACT_REP=$(q svc_facturacion "SELECT count(*) FROM (SELECT pedido_id FROM facturas GROUP BY pedido_id HAVING count(*) > 1) x")
RAS_REP=$(q svc_rastreo "SELECT count(*) FROM (SELECT message_id FROM eventos_seguimiento GROUP BY message_id HAVING count(*) > 1) x")
NOT_REP=$(q svc_notificaciones "SELECT count(*) FROM (SELECT pedido_id, tipo FROM notificaciones GROUP BY 1, 2 HAVING count(*) > 1) x")
RES_REP=$(q svc_credito "SELECT count(*) FROM reservas WHERE estado='RESERVADA'")
LIBERADAS=$(q svc_credito "SELECT count(*) FROM reservas WHERE estado='LIBERADA'")
USADO=$(q svc_credito "SELECT coalesce(sum(usado),0) FROM cupos")
TOTAL_CONF=$(q svc_pedidos "SELECT coalesce(sum(total),0) FROM pedidos WHERE estado='CONFIRMADO'")
ASIG=$(q svc_despacho "SELECT count(*) FROM asignaciones")
SAGA=$(q svc_pedidos "SELECT string_agg(estado || '=' || n, '  ' ORDER BY estado) FROM (SELECT estado, count(*) n FROM saga_pedido GROUP BY 1) x")
NO_FINAL=$(q svc_pedidos "SELECT count(*) FROM saga_pedido WHERE estado NOT IN ('CONFIRMADO','CANCELADO')")
COMPENSADAS=$(q svc_pedidos "SELECT count(DISTINCT pedido_id) FROM saga_transiciones WHERE hacia='COMPENSANDO'")
CANC_COMP=$(q svc_pedidos "SELECT count(*) FROM saga_pedido s JOIN saga_transiciones t ON t.pedido_id=s.pedido_id AND t.hacia='COMPENSANDO' WHERE s.estado='CANCELADO'")
CONF=$(q svc_pedidos "SELECT count(*) FROM pedidos WHERE estado='CONFIRMADO'")

fila() { printf '%-52s %14s %14s  %s\n' "$1" "$2" "$3" "$4"; }
ok() { [ "$1" = "$2" ] && echo "OK" || echo "REVISAR"; }
{
  echo "Verificacion de la prueba de no perdida de mensajes - $(date -u '+%F %T') UTC (primario: $L)"
  echo
  fila "Metrica" "Esperado" "Medido" "Resultado"
  fila "Pedidos registrados (svc_pedidos.pedidos)" "N=$N" "$N" ""
  fila "PedidoCreado publicados desde el outbox" "$N" "$CREADOS" "$(ok $N $CREADOS)"
  fila "Mensajes pendientes en los tres outbox" "0" "$PEND" "$(ok 0 $PEND)"
  fila "Procesados por el orquestador (q.saga-pedidos)" "$((E_CRED + E_DESP))" "$(proc svc_pedidos)" "$(ok $((E_CRED + E_DESP)) $(proc svc_pedidos))"
  fila "Procesados por credito (q.credito)" "$((E_RES + E_LIB))" "$(proc svc_credito)" "$(ok $((E_RES + E_LIB)) $(proc svc_credito))"
  fila "Procesados por despacho (q.despacho)" "$E_ASIG" "$(proc svc_despacho)" "$(ok $E_ASIG $(proc svc_despacho))"
  fila "Procesados por rastreo (q.rastreo)" "$((CREADOS + E_CONF + E_CANC + E_VA))" "$(proc svc_rastreo)" "$(ok $((CREADOS + E_CONF + E_CANC + E_VA)) $(proc svc_rastreo))"
  fila "Procesados por facturacion (q.facturacion)" "$E_CONF" "$(proc svc_facturacion)" "$(ok $E_CONF $(proc svc_facturacion))"
  fila "Procesados por notificaciones (q.notificaciones)" "$((E_CONF + E_CANC))" "$(proc svc_notificaciones)" "$(ok $((E_CONF + E_CANC)) $(proc svc_notificaciones))"
  fila "Facturas emitidas = pedidos confirmados" "$CONF" "$FACT" "$(ok $CONF $FACT)"
  fila "Facturas duplicadas (GROUP BY pedido_id)" "0" "$FACT_REP" "$(ok 0 $FACT_REP)"
  fila "Eventos de rastreo repetidos (por message_id)" "0" "$RAS_REP" "$(ok 0 $RAS_REP)"
  fila "Notificaciones repetidas (pedido y tipo)" "0" "$NOT_REP" "$(ok 0 $NOT_REP)"
  fila "Cupos reservados vigentes = confirmados" "$CONF" "$RES_REP" "$(ok $CONF $RES_REP)"
  fila "Cupo usado = suma de pedidos confirmados (US\$)" "$TOTAL_CONF" "$USADO" "$(ok $TOTAL_CONF $USADO)"
  fila "Vehiculos asignados = confirmados" "$CONF" "$ASIG" "$(ok $CONF $ASIG)"
  fila "SAGA en estado no final" "0" "$NO_FINAL" "$(ok 0 $NO_FINAL)"
  fila "SAGA compensadas = cupos liberados (C2)" "$COMPENSADAS" "$LIBERADAS" "$(ok $COMPENSADAS $LIBERADAS)"
  fila "SAGA compensadas que terminaron CANCELADO (C1)" "$COMPENSADAS" "$CANC_COMP" "$(ok $COMPENSADAS $CANC_COMP)"
  echo
  echo "SAGA por estado: $SAGA"
  echo "Duplicados descartados por idempotencia: orquestador=$(dups svc_pedidos) credito=$(dups svc_credito) despacho=$(dups svc_despacho) rastreo=$(dups svc_rastreo) facturacion=$(dups svc_facturacion) notificaciones=$(dups svc_notificaciones)"
  echo "Mensajes en las DLQ (deben corresponder solo a pruebas dirigidas, justificadas):"
  echo "$DLQ" | sed 's/^/   /'
} > "$SALIDA"
[ "$SALIDA" = /dev/stdout ] || { cat "$SALIDA"; echo "Guardado en $SALIDA"; }
