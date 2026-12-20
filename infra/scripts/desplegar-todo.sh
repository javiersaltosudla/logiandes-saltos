#!/usr/bin/env bash
# Proyecto Final, Componente 2: despliegue COMPLETO de LogiAndes desde cero con un solo comando
# (make up). Mide el tiempo de cada fase y el total: ese total es el RTO de una perdida total del sitio
# (reconstruir todo en una cuenta o region vacia, sin contar la restauracion de los datos de negocio,
# que se mide aparte con data/scripts/prueba-restauracion-pf.sh).
# Uso (WSL, raiz del repositorio):
#   infra/scripts/desplegar-todo.sh               # todas las fases
#   infra/scripts/desplegar-todo.sh mensajeria    # reanuda desde una fase (si una fallo)
# Fases: infra datos almacenamiento mensajeria kubernetes plataforma observabilidad generador prueba
# Requisitos (make preflight): tofu, kubectl, helm, istioctl, jq, python3; infra/envs/dev/terraform.tfvars
# (copia del ejemplo con la seccion del PF); ~/.logiandes-secretos.env (TF_VAR_*); 'Include
# logiandes.conf' en ~/.ssh/config. Ningun secreto se escribe en el repositorio ni en la linea de comandos.
set -euo pipefail
source "$(dirname "$0")/comun-pf.sh"
FASES=(infra datos almacenamiento mensajeria kubernetes plataforma observabilidad generador prueba)
DESDE="${1:-infra}"
REG="$RAIZ/infra/evidencias/despliegue-$(date -u +%Y%m%dT%H%M%SZ).txt"
source "$HOME/.logiandes-secretos.env"
[ -f "$HOME/.logiandes-servicios.env" ] && source "$HOME/.logiandes-servicios.env"
REPO1=$(ruta_repo1)

fase_infra() {
  (cd "$DEV" && tofu init -input=false >/dev/null && \
   tofu apply -input=false -auto-approve -var "pgbackrest_repo_path=$REPO1")
  config_ssh
  marca "Esperando cloud-init en todas las VM..."
  for h in $(hosts_ssh); do
    for _ in $(seq 1 30); do ssh -o ConnectTimeout=10 "$h" true 2>/dev/null && break; sleep 10; done
    ssh "$h" 'cloud-init status --wait >/dev/null; echo "$(hostname): $(cloud-init status | tail -1)"'
  done
}

fase_datos() {
  marca "Esperando el cluster Patroni (3 miembros, 1 lider)..."
  for _ in $(seq 1 60); do
    N=$(ssh logiandes-pg1 "sudo -u postgres patronictl -c /etc/patroni/patroni.yml list -f json" 2>/dev/null \
        | python3 -c 'import sys, json; m = json.load(sys.stdin); print(sum(x["State"] in ("running", "streaming") for x in m))' || echo 0)
    [ "$N" = 3 ] && break; sleep 10
  done
  ssh logiandes-pg1 "sudo -u postgres patronictl -c /etc/patroni/patroni.yml list"
  ssh "logiandes-$(lider_pg)" "sudo -u postgres psql -XAtc 'SHOW shared_preload_libraries'"
}

fase_almacenamiento() {
  "$RAIZ/storage/scripts/generar-tls-almacenamiento.sh"
  tar -C "$RAIZ/storage" -czf - --exclude=evidencias . | ssh logiandes-storage 'tar -C /opt/logiandes-storage -xzf -'
  ssh logiandes-storage 'cd /opt/logiandes-storage && scripts/generar-secretos.sh && \
    docker compose -f compose/docker-compose.yml pull -q && scripts/openbao-inicializar.sh'
  # Fragmentos y token raiz: a WSL (600) y fuera de la VM. Nunca pasan por la pantalla ni por Git.
  # Solo si OpenBao se acaba de inicializar (el archivo existe en la VM): al reanudar la fase no se toca
  # la copia de WSL ni se vuelve a configurar OpenBao.
  if ssh logiandes-storage 'test -s ~/openbao-init.json'; then
    ( umask 077; ssh logiandes-storage 'cat ~/openbao-init.json' > "$HOME/.logiandes-openbao-init.json.tmp" )
    jq -e '.root_token' "$HOME/.logiandes-openbao-init.json.tmp" >/dev/null
    mv "$HOME/.logiandes-openbao-init.json.tmp" "$HOME/.logiandes-openbao-init.json"
    ssh logiandes-storage 'shred -u ~/openbao-init.json 2>/dev/null || rm -f ~/openbao-init.json'
    jq -r .root_token "$HOME/.logiandes-openbao-init.json" \
      | ssh logiandes-storage 'cd /opt/logiandes-storage && scripts/openbao-configurar.sh' >/dev/null
  fi
  ssh logiandes-storage 'cd /opt/logiandes-storage && docker compose -f compose/docker-compose.yml up -d && \
    sleep 20 && scripts/configurar-buckets.sh && scripts/crear-cuentas.sh'
  marca "repo2 de pgBackRest en pg1, pg2 y pg3 (secretos por la entrada estandar)"
  for n in pg1 pg2 pg3; do
    ssh logiandes-storage 'cd /opt/logiandes-storage && . secretos/servicios.env && printf "%s\n%s\n" "$SVC_PGBACKREST_SECRET" "$REPO2_CIPHER_PASS"' \
      | ssh "logiandes-$n" 'sudo logiandes-configurar-repo2.sh respaldo' >/dev/null
  done
  if grep -Eq '^[[:space:]]*Host logiandes-pgrestore' "$HOME/.ssh/logiandes.conf"; then
    ssh logiandes-storage 'cd /opt/logiandes-storage && . secretos/servicios.env && printf "%s\n%s\n" "$SVC_PGRESTORE_SECRET" "$REPO2_CIPHER_PASS"' \
      | ssh logiandes-pgrestore 'sudo logiandes-configurar-repo2.sh restauracion' >/dev/null
  fi
  L=$(lider_pg)
  ssh "logiandes-$L" 'sudo -u postgres pgbackrest --stanza=logiandes stanza-create && \
    sudo -u postgres pgbackrest --stanza=logiandes check && sudo -u postgres logiandes-respaldo.sh full 2 && \
    sudo -u postgres logiandes-respaldo.sh full 1'
}

fase_mensajeria() {
  "$RAIZ/messaging/scripts/generar-secretos.sh" || true      # solo crea el archivo la primera vez
  source "$HOME/.logiandes-servicios.env"
  "$RAIZ/messaging/scripts/generar-tls-mensajeria.sh"
  "$RAIZ/messaging/scripts/desplegar-nodos.sh"
  "$RAIZ/messaging/scripts/configurar-cluster.sh"
}

fase_kubernetes() {
  tunel_arriba
  "$RAIZ/k8s/scripts/kubeconfig.sh"
  kubectl wait --for=condition=Ready node --all --timeout=5m
  "$RAIZ/k8s/scripts/generar-secretos-t6.sh"; source "$HOME/.logiandes-servicios.env"
  "$RAIZ/k8s/scripts/generar-tls-borde.sh"
  "$RAIZ/services/scripts/preparar-bases.sh"
  "$RAIZ/k8s/scripts/construir-imagen.sh"
  "$RAIZ/k8s/scripts/instalar-istio.sh"
  "$RAIZ/k8s/scripts/desplegar.sh"
  "$RAIZ/k8s/scripts/configurar-keycloak.sh"; source "$HOME/.logiandes-servicios.env"
  "$RAIZ/k8s/scripts/modo-waf.sh" On
}

fase_plataforma() {
  tunel_arriba
  "$RAIZ/scaling/crear-secretos-escalado.sh"; source "$HOME/.logiandes-servicios.env"
  "$RAIZ/scaling/instalar-plataforma.sh"
  kubectl apply -k "$RAIZ/scaling"
}

fase_observabilidad() { tunel_arriba; "$RAIZ/observability/instalar-observabilidad.sh"; }
fase_generador()      { tunel_arriba; "$RAIZ/load/preparar-generador.sh"; }
fase_prueba()         { tunel_arriba; "$RAIZ/infra/scripts/probar-todo.sh"; }

{
  echo "Despliegue completo de LogiAndes - inicio $(date -u '+%F %T') UTC - repo1 $REPO1"
  printf '%-16s %10s\n' "Fase" "Segundos"
} | tee "$REG"
INICIO=$(date +%s); activo=0
for f in "${FASES[@]}"; do
  [ "$f" = "$DESDE" ] && activo=1
  [ "$activo" = 1 ] || continue
  marca "=== Fase $f"
  t=$(date +%s)
  # Cada fase corre en su propio subproceso: carga de nuevo los secretos (las fases anteriores pueden
  # haber agregado variables a ~/.logiandes-servicios.env).
  ( [ -f "$HOME/.logiandes-servicios.env" ] && source "$HOME/.logiandes-servicios.env"; "fase_$f" ) 2>&1 | sed "s/^/  [$f] /"
  printf '%-16s %10s\n' "$f" "$(( $(date +%s) - t ))" | tee -a "$REG"
done
TOTAL=$(( $(date +%s) - INICIO ))
printf '%-16s %10s   (%d min %d s)\n' "TOTAL" "$TOTAL" $((TOTAL / 60)) $((TOTAL % 60)) | tee -a "$REG"
echo "Registro: $REG"
