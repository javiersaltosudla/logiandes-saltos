# Funciones comunes de la orquestacion del Proyecto Final (se carga con "source").
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DEV="$RAIZ/infra/envs/dev"
PF_ENV="$HOME/.logiandes-pf.env"            # ruta del repo1 de pgBackRest de este despliegue (sin secretos)
TUNEL_PID="$HOME/.logiandes-tunel.pid"
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/logiandes-t6.yaml}"
marca() { echo "[$(date -u +%T)] $*"; }

# Ruta del repositorio 1 de pgBackRest: UNICA por reconstruccion. Un cluster nuevo tiene otro
# identificador de sistema y pgBackRest rechaza una stanza existente de un cluster anterior.
ruta_repo1() {
  [ -f "$PF_ENV" ] && source "$PF_ENV"
  if [ -z "${PGBACKREST_REPO_PATH:-}" ]; then
    PGBACKREST_REPO_PATH="/logiandes/pf-$(date -u +%Y%m%d%H%M)"
    echo "PGBACKREST_REPO_PATH=$PGBACKREST_REPO_PATH" > "$PF_ENV"; chmod 600 "$PF_ENV"
  fi
  echo "$PGBACKREST_REPO_PATH"
}

# ~/.ssh/logiandes.conf desde las salidas de OpenTofu, con un archivo de huellas propio que se vacia en
# cada reconstruccion (las VM nuevas reutilizan IP pero traen claves de host nuevas).
config_ssh() {
  local dest="$HOME/.ssh/logiandes.conf"
  { (cd "$DEV" && tofu output -raw ssh_config); (cd "$DEV" && tofu output -raw ssh_config_datos); } \
    | sed 's#^\(\s*\)StrictHostKeyChecking accept-new#\1StrictHostKeyChecking accept-new\n\1UserKnownHostsFile ~/.ssh/logiandes_known_hosts#' > "$dest"
  chmod 600 "$dest"; : > "$HOME/.ssh/logiandes_known_hosts"; chmod 600 "$HOME/.ssh/logiandes_known_hosts"
  grep -Eq '^Include (~/.ssh/)?logiandes.conf' "$HOME/.ssh/config" 2>/dev/null \
    || { echo "Agregue 'Include logiandes.conf' al inicio de ~/.ssh/config"; return 1; }
}

hosts_ssh() { grep -E '^[[:space:]]*Host logiandes-' "$HOME/.ssh/logiandes.conf" | awk '{print $2}'; }

tunel_arriba() {
  if [ -f "$TUNEL_PID" ] && kill -0 "$(cat "$TUNEL_PID")" 2>/dev/null; then return 0; fi
  nohup "$RAIZ/k8s/scripts/tunel.sh" >/dev/null 2>&1 & echo $! > "$TUNEL_PID"
  for _ in $(seq 1 20); do (exec 3<>/dev/tcp/127.0.0.1/6443) 2>/dev/null && return 0; sleep 1; done
  echo "El tunel no abrio el puerto 6443"; return 1
}
tunel_abajo() { [ -f "$TUNEL_PID" ] && kill "$(cat "$TUNEL_PID")" 2>/dev/null; rm -f "$TUNEL_PID"; }

lider_pg() {
  for n in pg1 pg2 pg3; do
    ssh -o ConnectTimeout=5 "logiandes-$n" "sudo -u postgres patronictl -c /etc/patroni/patroni.yml list -f json" 2>/dev/null \
      | python3 -c 'import sys, json; print(next((m["Member"] for m in json.load(sys.stdin) if m.get("Role") == "Leader"), ""))' && return 0
  done
}
