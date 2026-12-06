#!/bin/bash
# Configura un nodo de la capa de datos de LogiAndes en su primer arranque (lo ejecuta cloud-init).
# El rol llega en /etc/logiandes/nodo.env: pg (PostgreSQL + Patroni + etcd), proxy (HAProxy)
# o restore (nodo aislado para la restauracion PITR).
# Registro completo: /var/log/logiandes-bootstrap.log
set -euo pipefail
exec > >(tee -a /var/log/logiandes-bootstrap.log) 2>&1

# shellcheck disable=SC1091
source /etc/logiandes/nodo.env
export DEBIAN_FRONTEND=noninteractive
APT=(apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)
PG_MAJOR=16

log() { echo "[$(date -u +%FT%TZ)] $*"; }

esperar_internet() {
  # Las subredes privadas salen por el NAT Gateway; puede tardar unos minutos en estar listo.
  for _ in $(seq 1 60); do
    if curl -fsS -m 5 -o /dev/null https://apt.postgresql.org/; then return 0; fi
    log "Esperando salida a Internet por el NAT Gateway..."
    sleep 10
  done
  log "ERROR: sin salida a Internet. Revise enable_nat_gateway = true."
  exit 1
}

instalar_repositorio_pgdg() {
  # Repositorio oficial de PostgreSQL (PGDG): PostgreSQL 16, Patroni 4 y pgBackRest actuales.
  "${APT[@]}" update
  "${APT[@]}" install postgresql-common ca-certificates curl jq
  # Evita que el paquete cree el cluster "main": el cluster lo crea Patroni.
  local f=/etc/postgresql-common/createcluster.conf
  if grep -q '^create_main_cluster' "$f"; then
    sed -i 's/^create_main_cluster.*/create_main_cluster = false/' "$f"
  else
    echo 'create_main_cluster = false' >> "$f"
  fi
  echo | /usr/share/postgresql-common/pgdg/apt.postgresql.org.sh
  "${APT[@]}" update
}

instalar_tls() {
  install -d -o postgres -g postgres -m 0750 /etc/postgresql-tls
  install -o postgres -g postgres -m 0644 /etc/logiandes/tls/ca.crt /etc/postgresql-tls/ca.crt
  install -o postgres -g postgres -m 0644 /etc/logiandes/tls/server.crt /etc/postgresql-tls/server.crt
  install -o postgres -g postgres -m 0600 /etc/logiandes/tls/server.key /etc/postgresql-tls/server.key
  rm -rf /etc/logiandes/tls
}

instalar_pgbackrest_conf() {
  install -d -o postgres -g postgres -m 0750 /etc/pgbackrest /etc/pgbackrest/conf.d \
    /var/log/pgbackrest /var/spool/pgbackrest
  install -o postgres -g postgres -m 0640 /etc/logiandes/pgbackrest.conf /etc/pgbackrest/pgbackrest.conf
  install -o postgres -g postgres -m 0600 /etc/logiandes/cifrado.conf /etc/pgbackrest/conf.d/cifrado.conf
  rm -f /etc/logiandes/cifrado.conf
}

configurar_pg() {
  esperar_internet
  instalar_repositorio_pgdg
  "${APT[@]}" install "postgresql-${PG_MAJOR}" patroni python3-etcd pgbackrest etcd-server etcd-client
  # Los servicios que traen los paquetes se reemplazan por unidades propias.
  systemctl disable --now patroni.service 2>/dev/null || true
  systemctl disable --now etcd.service 2>/dev/null || true

  instalar_tls
  instalar_pgbackrest_conf

  install -d -o postgres -g postgres -m 0750 /etc/patroni
  install -o postgres -g postgres -m 0600 /etc/logiandes/patroni.yml /etc/patroni/patroni.yml
  rm -f /etc/logiandes/patroni.yml
  install -d -o postgres -g postgres -m 0700 "/var/lib/postgresql/${PG_MAJOR}"

  # Atajo para administrar el cluster: pgctl list, pgctl edit-config, ...
  cat > /usr/local/bin/pgctl <<'SH'
#!/bin/bash
exec sudo -u postgres patronictl -c /etc/patroni/patroni.yml "$@"
SH
  chmod 0755 /usr/local/bin/pgctl

  # etcd: un miembro por nodo; el cluster se forma cuando arrancan los tres.
  id etcd >/dev/null 2>&1 || useradd --system --home /var/lib/etcd --shell /usr/sbin/nologin etcd
  install -d -o etcd -g etcd -m 0700 /var/lib/etcd/logiandes
  systemctl daemon-reload
  systemctl enable --now --no-block logiandes-etcd.service

  log "Esperando el quorum de etcd..."
  for _ in $(seq 1 90); do
    if ETCDCTL_API=3 etcdctl --endpoints=http://127.0.0.1:2379 endpoint health >/dev/null 2>&1; then break; fi
    sleep 10
  done
  ETCDCTL_API=3 etcdctl --endpoints=http://127.0.0.1:2379 member list

  systemctl enable --now logiandes-patroni.service
  log "Patroni iniciado en ${NODE_NAME}. Verifique con: pgctl list"
}

configurar_proxy() {
  esperar_internet
  "${APT[@]}" update
  "${APT[@]}" install haproxy
  install -m 0644 /etc/logiandes/haproxy.cfg /etc/haproxy/haproxy.cfg
  haproxy -c -f /etc/haproxy/haproxy.cfg
  systemctl enable haproxy
  systemctl restart haproxy
  log "HAProxy listo: 5432 lectura-escritura, 5433 solo lectura."
}

configurar_restore() {
  esperar_internet
  instalar_repositorio_pgdg
  "${APT[@]}" install "postgresql-${PG_MAJOR}" pgbackrest
  instalar_tls
  instalar_pgbackrest_conf
  install -d -o postgres -g postgres -m 0700 "/var/lib/postgresql/${PG_MAJOR}"
  log "Nodo de restauracion listo. Verifique con: sudo -u postgres pgbackrest --stanza=logiandes info"
}

# Tarea 4: apt solo por IPv4 (la subred privada no tiene salida IPv6; en la Tarea 3 un intento
# por IPv6 dejo a pg1 sin paquetes y hubo que repetir el bootstrap).
echo 'Acquire::ForceIPv4 "true";' > /etc/apt/apt.conf.d/99-forzar-ipv4

log "Inicio del bootstrap: rol=${ROLE} nodo=${NODE_NAME} ip=${NODE_IP}"
case "${ROLE}" in
  pg) configurar_pg ;;
  proxy) configurar_proxy ;;
  restore) configurar_restore ;;
  *) log "Rol desconocido: ${ROLE}"; exit 1 ;;
esac
log "Bootstrap terminado."
