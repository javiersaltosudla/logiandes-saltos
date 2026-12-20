#!/usr/bin/env bash
# Proyecto Final, Componente 5: prueba de restauracion desde el repositorio de respaldos en el
# almacenamiento S3 compatible de la Tarea 4 (pgBackRest repo2), con control de integridad de los DATOS
# DE NEGOCIO del Proyecto Final (svc_pedidos y svc_facturacion).
#   1. huella (cantidad + suma + md5 ordenado) de pedidos y facturas en el primario, SIN carga en curso;
#   2. respaldo en repo2 desde el primario (incr por defecto; full si se pasa "full");
#   3. restauracion en el nodo aislado pgrestore (cuenta de solo lectura svc-pgrestore) y promocion;
#   4. misma huella en la copia restaurada: deben coincidir (RPO del respaldo = 0 respecto del punto
#      del respaldo) y se reporta el tiempo total (RTO de la restauracion).
# Requisitos: enable_restore_node = true y pgrestore configurado (infra/scripts/desplegar-todo.sh lo
# hace; a mano: sudo logiandes-configurar-repo2.sh restauracion). Sin carga: detenga k6 antes.
# Uso (WSL): data/scripts/prueba-restauracion-pf.sh [incr|full]
set -euo pipefail
TIPO="${1:-incr}"
RAIZ="$(cd "$(dirname "$0")/../.." && pwd)"
SALIDA="$RAIZ/data/evidencias/restauracion-pf-$(date -u +%Y%m%dT%H%M%SZ).txt"; mkdir -p "$(dirname "$SALIDA")"
L=""
for n in pg1 pg2 pg3; do
  L=$(ssh -o ConnectTimeout=5 "logiandes-$n" "sudo -u postgres patronictl -c /etc/patroni/patroni.yml list -f json" 2>/dev/null \
      | python3 -c 'import sys, json; print(next((m["Member"] for m in json.load(sys.stdin) if m.get("Role") == "Leader"), ""))') || true
  [ -n "$L" ] && break
done
[ -n "$L" ] || { echo "No se encontro el primario."; exit 1; }
HUELLA_P="SELECT 'pedidos=' || count(*) || ' suma=' || coalesce(sum(total),0) || ' md5=' || md5(coalesce(string_agg(id || ':' || estado || ':' || total, ',' ORDER BY id), '')) FROM pedidos"
HUELLA_F="SELECT 'facturas=' || count(*) || ' suma=' || coalesce(sum(total),0) || ' md5=' || md5(coalesce(string_agg(numero || ':' || pedido_id || ':' || total, ',' ORDER BY id), '')) FROM facturas"
h() { echo "$3" | ssh "logiandes-$1" "sudo -u postgres psql -h /var/run/postgresql -XAtq -d $2 -f -"; }
{
  echo "== Prueba de restauracion desde repo2 - $(date -u '+%F %T') UTC (primario: $L, respaldo: $TIPO)"
  P1=$(h "$L" svc_pedidos "$HUELLA_P"); F1=$(h "$L" svc_facturacion "$HUELLA_F")
  echo "Primario    svc_pedidos     $P1"
  echo "Primario    svc_facturacion $F1"
  T0=$(date +%s)
  ssh "logiandes-$L" "sudo -u postgres logiandes-respaldo.sh $TIPO 2" | tail -n 3
  T1=$(date +%s); echo "Respaldo $TIPO en repo2: $((T1 - T0)) s"
  ssh logiandes-pgrestore 'sudo -u postgres pgbackrest --stanza=logiandes --repo=2 info' | sed -n 1,20p
  # El script de la Tarea 4 termina con un control sobre la base "logiandes" de la Tarea 3, que en el
  # Proyecto Final puede no existir: su codigo de salida no cuenta; la integridad se mide abajo.
  ssh logiandes-pgrestore 'sudo logiandes-restaurar-prueba-repo2.sh' 2>&1 | grep -E 'Copia|Recuperacion|Total' || true
  T2=$(date +%s); echo "Restauracion completa (copia + recuperacion + promocion): $((T2 - T1)) s"
  P2=$(h pgrestore svc_pedidos "$HUELLA_P"); F2=$(h pgrestore svc_facturacion "$HUELLA_F")
  echo "Restaurado  svc_pedidos     $P2"
  echo "Restaurado  svc_facturacion $F2"
  [ "$P1" = "$P2" ] && [ "$F1" = "$F2" ] && echo "RESULTADO: huellas IDENTICAS (integridad OK)" || echo "RESULTADO: huellas DISTINTAS (revisar)"
} | tee "$SALIDA"
echo "Evidencia: $SALIDA"
