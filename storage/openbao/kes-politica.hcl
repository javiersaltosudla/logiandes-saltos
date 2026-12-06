# Politica de OpenBao para KES: solo puede crear, leer, listar y borrar sus propias claves
# bajo kv/kes/ (motor K/V version 2). No puede leer ningun otro secreto de OpenBao.
path "kv/data/kes/*" {
  capabilities = ["create", "read"]
}

path "kv/metadata/kes/*" {
  capabilities = ["list", "delete"]
}
