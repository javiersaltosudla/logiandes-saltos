#!/usr/bin/env bash
# Proyecto Final, Componente 3: demuestra que la alerta por tasa de consumo del presupuesto funciona y
# mide cuanto tarda en dispararse y en resolverse (como el Laboratorio 2 de la Sesion 11).
#   1. aplica la regla de demostracion (ventanas 5 min / 1 min en lugar de 1 h / 5 min);
#   2. con carga en curso (en otra terminal: load/ejecutar.sh moderada alerta), inyecta 503 en el 5 %
#      de las solicitudes a pedidos-api;
#   3. espera a que Alertmanager tenga la alerta activa y anota el tiempo;
#   4. retira la falla, espera la resolucion y BORRA la regla de demostracion.
# Capturas: Grafana (tablero Operacion: tasa de quema y presupuesto) y Alertmanager (alerta activa).
set -uo pipefail
source "$(dirname "$0")/../k8s/scripts/comun.sh"
EV="$RAIZ/chaos/evidencias/alerta-$(date -u +%Y%m%dT%H%M%SZ)"; mkdir -p "$EV"; LOG="$EV/linea-de-tiempo.txt"
hito() { echo "$(date -u +%FT%T.%3NZ) $*" | tee -a "$LOG"; }
if ! curl -s -o /dev/null http://127.0.0.1:9093/-/ready; then
  kubectl -n monitoreo port-forward svc/kps-alertmanager 9093:9093 >/dev/null 2>&1 & PF=$!; sleep 4
fi
trap '[ -n "${PF:-}" ] && kill "$PF" 2>/dev/null; kubectl delete -f "$RAIZ/chaos/latencia/errores-pedidos.yaml" --ignore-not-found >/dev/null' EXIT
activa() { curl -s 'http://127.0.0.1:9093/api/v2/alerts?active=true' \
  | python3 -c 'import sys, json; print(any(a["labels"].get("alertname") == "PedidosDisponibilidadQuemaRapidaDemo" for a in json.load(sys.stdin)))'; }

kubectl apply -f "$RAIZ/observability/reglas/slo-pedidos-demo.yaml"
hito "Regla de demostracion aplicada; 60 s para que Prometheus la cargue"
sleep 60
T0=$(date +%s); hito "T0: 503 inyectado en el 5 % de las solicitudes a pedidos-api"
kubectl apply -f "$RAIZ/chaos/latencia/errores-pedidos.yaml"
until [ "$(activa)" = True ]; do sleep 10; [ $(( $(date +%s) - T0 )) -gt 900 ] && { hito "La alerta no llego en 15 min"; break; }; done
hito "Alerta activa en Alertmanager: $(( $(date +%s) - T0 )) s despues de T0. TOME AHORA LAS CAPTURAS (3 minutos)"
curl -s 'http://127.0.0.1:9093/api/v2/alerts?active=true' | python3 -m json.tool > "$EV/alertas-activas.json"
sleep 180
T1=$(date +%s); hito "T1: se retira la falla"
kubectl delete -f "$RAIZ/chaos/latencia/errores-pedidos.yaml"
until [ "$(activa)" = False ]; do sleep 15; [ $(( $(date +%s) - T1 )) -gt 900 ] && break; done
hito "Alerta resuelta: $(( $(date +%s) - T1 )) s despues de T1"
kubectl delete -f "$RAIZ/observability/reglas/slo-pedidos-demo.yaml"
hito "Regla de demostracion borrada. Evidencia en $EV"
