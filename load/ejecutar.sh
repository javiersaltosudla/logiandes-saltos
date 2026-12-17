#!/usr/bin/env bash
# Tarea 7, Pasos 1, 4 y 5: ejecuta un perfil de carga desde app-1 y registra el escalado.
#   load/ejecutar.sh <moderada|rampa|pico|sostenida> [etiqueta]      (etiqueta: inicial, ajuste-A1, ...)
# Variables opcionales: TASA_MEDIA (50), OBSERVAR_S (420: segundos de registro despues de la carga,
# para ver bajar las replicas), DURACION (solo sostenida, 20m).
# Que hace:
#   1. abre (si hace falta) un port-forward a Prometheus en 127.0.0.1:9090;
#   2. arranca load/registrar.py (cada 15 s) -> load/resultados/<id>.csv;
#   3. ejecuta k6 en app-1 (el secreto del cliente viaja por la entrada estandar);
#   4. sigue registrando OBSERVAR_S segundos, guarda el estado del HPA, de KEDA y los eventos;
#   5. imprime el resumen (load/resumir.py) con la fila para la Tabla 1 y la ventana para Grafana.
set -uo pipefail
source "$(dirname "$0")/../k8s/scripts/comun.sh"
PERFIL="${1:?Uso: ejecutar.sh moderada|rampa|pico|sostenida [etiqueta]}"; ET="${2:-inicial}"
case "$PERFIL" in moderada|rampa|pico|sostenida) ;; *) echo "Perfil desconocido: $PERFIL"; exit 1;; esac
: "${KC_SECRET_FARMASUR:?Cargue ~/.logiandes-servicios.env}"
TASA_MEDIA="${TASA_MEDIA:-50}"; OBSERVAR_S="${OBSERVAR_S:-420}"; DURACION="${DURACION:-20m}"
RES="$RAIZ/load/resultados"; mkdir -p "$RES"
ID="$PERFIL-$ET-$(date -u +%Y%m%dT%H%M%SZ)"

if ! curl -s -o /dev/null http://127.0.0.1:9090/-/ready; then
  kubectl -n monitoreo port-forward svc/kps-prometheus 9090:9090 >/dev/null 2>&1 & PF=$!
  sleep 4
fi
trap '[ -n "${REG:-}" ] && kill "$REG" 2>/dev/null; [ -n "${PF:-}" ] && kill "$PF" 2>/dev/null' EXIT
python3 "$RAIZ/load/registrar.py" --salida "$RES/$ID.csv" & REG=$!
kubectl -n logiandes get hpa,scaledobject > "$RES/$ID-estado-antes.txt" 2>&1
sleep 20   # algunos registros de base antes de la carga

INICIO=$(date -u +%FT%TZ)
marca "INICIO $PERFIL ($ET) - id $ID - carga media $TASA_MEDIA pedidos/s"
ssh logiandes-app-1 "read -r KC_SECRET; export KC_SECRET; cd /opt/logiandes-carga && \
  SSL_CERT_FILE=/opt/logiandes-carga/ca.crt k6 run --quiet -e PERFIL=$PERFIL -e ETIQUETA=$ET -e ID=$ID \
  -e TASA_MEDIA=$TASA_MEDIA -e DURACION=$DURACION $PERFIL.js" <<< "$KC_SECRET_FARMASUR" | tee "$RES/$ID-k6.txt"
FIN=$(date -u +%FT%TZ)
scp -q "logiandes-app-1:/opt/logiandes-carga/resultados/$ID.json" "$RES/$ID-k6.json"
marca "FIN de la carga. Se sigue registrando $OBSERVAR_S s para ver la bajada de replicas y el vaciado de colas..."
sleep "$OBSERVAR_S"
kill "$REG" 2>/dev/null; wait "$REG" 2>/dev/null; REG=""
{
  echo "== HPA y ScaledObjects al terminar"; kubectl -n logiandes get hpa,scaledobject
  echo; echo "== Eventos de escalado (HPA) desde el inicio"
  kubectl -n logiandes describe hpa pedidos-api | sed -n '/Events:/,$p'
  echo; echo "== Eventos de los despliegues que escalan"
  kubectl -n logiandes get events --sort-by=.lastTimestamp | grep -E 'ScalingReplicaSet|SuccessfulRescale|KEDAScale|FailedScheduling' | tail -n 40
} > "$RES/$ID-eventos.txt" 2>&1
DESDE=0; [ "$PERFIL" = pico ] && DESDE=170
python3 "$RAIZ/load/resumir.py" "$RES/$ID.csv" "$RES/$ID-k6.json" --inicio "$INICIO" --fin-carga "$FIN" \
  --buscar-desde-s "$DESDE" | tee "$RES/$ID-resumen.txt"
echo
echo "Ventana para Grafana (tablero LogiAndes - Escalado): desde $INICIO hasta $(date -u +%FT%TZ) (UTC)"
[ "$PERFIL" = moderada ] && echo "Para dimensionar (Paso 1): scaling/dimensionar.py --desde $(date -u -d "@$(( $(date -d "$INICIO" +%s) + 120 ))" +%FT%TZ) --hasta $FIN"
echo "Archivos: $RES/$ID*"
