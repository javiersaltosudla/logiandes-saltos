#!/usr/bin/env bash
# Proyecto Final, Componente 2: destruye TODO el entorno (make down) y mide cuanto tarda.
#   1. desactiva el repo2 de pgBackRest en los nodos de datos (si no, el archivado de WAL falla mientras
#      el almacenamiento se apaga);
#   2. cierra el tunel; 3. tofu destroy con la misma ruta del repo1; 4. borra ~/.logiandes-pf.env para
#      que el proximo "make up" use una ruta nueva.
# El bucket de respaldos (repo1) y el bucket del estado remoto NO se borran (infra/bootstrap).
set -uo pipefail
source "$(dirname "$0")/comun-pf.sh"
source "$HOME/.logiandes-secretos.env"
read -rp "Se destruira TODO el entorno dev de LogiAndes. Escriba DESTRUIR para continuar: " r
[ "$r" = DESTRUIR ] || { echo "Cancelado."; exit 1; }
REPO1=$(ruta_repo1); T0=$(date +%s)
for n in pg1 pg2 pg3 pgrestore; do
  grep -Eq "^[[:space:]]*Host logiandes-$n\$" "$HOME/.ssh/logiandes.conf" 2>/dev/null && \
    ssh -o ConnectTimeout=10 "logiandes-$n" 'sudo logiandes-configurar-repo2.sh quitar' </dev/null || true
done
tunel_abajo
(cd "$DEV" && tofu destroy -input=false -auto-approve -var "pgbackrest_repo_path=$REPO1")
rm -f "$PF_ENV" "$HOME/.logiandes-openbao-init.json"
: > "$HOME/.ssh/logiandes_known_hosts"
echo "Destruccion completa en $(( $(date +%s) - T0 )) s ($(date -u '+%F %T') UTC)" | tee -a "$RAIZ/infra/evidencias/destruccion.txt"
