# OpenBao (fork de HashiCorp Vault) con almacenamiento integrado Raft persistente y TLS (Tarea 4).
# Desellado manual con Shamir: 3 fragmentos, umbral 2 (ver scripts/openbao-inicializar.sh).
# OpenBao no usa mlock desde la version 2.0 (la opcion disable_mlock ya no aplica).
ui = false

storage "raft" {
  path    = "/openbao/file"
  node_id = "openbao-1"
}

listener "tcp" {
  address         = "0.0.0.0:8200"
  cluster_address = "0.0.0.0:8201"
  tls_cert_file   = "/openbao/tls/openbao.crt"
  tls_key_file    = "/openbao/tls/openbao.key"
  tls_min_version = "tls12"
}

api_addr     = "https://openbao:8200"
cluster_addr = "https://openbao:8201"

# Registro de auditoria declarativo: OpenBao ya no permite crear dispositivos de auditoria
# por la API (por seguridad); se definen aqui y quedan activos al desellar.
audit "file" "file" {
  description = "Cada operacion de KES y de los administradores queda registrada"
  options {
    file_path = "/openbao/logs/audit.log"
  }
}
