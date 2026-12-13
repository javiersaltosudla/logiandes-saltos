# Variables y funciones comunes de los scripts de la Tarea 6 (se carga con "source").
# Se ejecutan en WSL, desde la raiz del repositorio, con el tunel SSH abierto (k8s/scripts/tunel.sh)
# y ~/.logiandes-servicios.env cargado.
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
K8S="$RAIZ/k8s"
EV="$K8S/evidencias"
CA="$RAIZ/data/tls/ca.crt"
NODO_IP="10.0.11.50"
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/logiandes-t6.yaml}"
API="https://api.logiandes.local:8443/api"
AUTH="https://auth.logiandes.local:8443/realms/logiandes/protocol/openid-connect"
mkdir -p "$EV"

marca() { echo "[$(date -u +%T)] $*"; }

# token <client_id>: access token con credenciales de cliente (integraciones confidenciales).
token() {
  local cliente=$1 secreto
  case "$cliente" in
    integracion-farmasur)  secreto="${KC_SECRET_FARMASUR:?Ejecute k8s/scripts/configurar-keycloak.sh}" ;;
    integracion-auditoria) secreto="${KC_SECRET_AUDITORIA:?Ejecute k8s/scripts/configurar-keycloak.sh}" ;;
    *) echo "cliente desconocido: $cliente" >&2; return 1 ;;
  esac
  curl -s --cacert "$CA" "$AUTH/token" -d grant_type=client_credentials \
       -d client_id="$cliente" --data-urlencode client_secret="$secreto" | jq -r .access_token
}

# claims <jwt>: carga util (payload) decodificada del JWT, sin verificar la firma.
claims() {
  python3 -c 'import sys,json,base64; p=sys.argv[1].split(".")[1]; p+="="*(-len(p)%4); print(json.dumps(json.loads(base64.urlsafe_b64decode(p)), indent=2, ensure_ascii=False))' "$1"
}
