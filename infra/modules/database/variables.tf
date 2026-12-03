variable "name" {
  description = "Prefijo de nombres de los recursos (por ejemplo, logiandes-dev)."
  type        = string
}

variable "region" {
  description = "Region de AWS (para el endpoint de S3 de pgBackRest)."
  type        = string
}

variable "vpc_id" {
  description = "ID de la VPC creada por el modulo network."
  type        = string
}

variable "data_subnet_ids" {
  description = "Mapa zona => ID de la subred de datos."
  type        = map(string)
}

variable "app_subnet_cidrs" {
  description = "CIDR de las subredes de aplicacion: los unicos origenes que llegan a los puertos 5432 y 5433 del HAProxy."
  type        = list(string)
}

variable "app_sg_id" {
  description = "Security group de los nodos de aplicacion (Tarea 2)."
  type        = string
}

variable "bastion_sg_id" {
  description = "Security group del bastion (Tarea 2)."
  type        = string
}

variable "data_sg_id" {
  description = "Security group de la subred de datos reservado en la Tarea 2; se asigna al HAProxy."
  type        = string
}

variable "ssh_public_key" {
  description = "Llave publica ed25519 del usuario deploy."
  type        = string

  validation {
    condition     = startswith(var.ssh_public_key, "ssh-ed25519 ")
    error_message = "Use una llave publica ed25519."
  }
}

variable "pg_nodes" {
  description = "Nodos de PostgreSQL + Patroni + etcd: nombre => zona e IP fija. Use un numero impar (3) para el quorum de etcd."
  type = map(object({
    az = string
    ip = string
  }))

  validation {
    condition     = length(var.pg_nodes) >= 3 && length(var.pg_nodes) % 2 == 1
    error_message = "etcd necesita un numero impar de nodos (3 o mas) para mantener el quorum."
  }
}

variable "proxy" {
  description = "Zona e IP fija del HAProxy (punto de acceso de lectura-escritura y de solo lectura)."
  type = object({
    az = string
    ip = string
  })
}

variable "restore_node" {
  description = "Zona e IP fija del nodo aislado para la restauracion PITR."
  type = object({
    az = string
    ip = string
  })
}

variable "enable_restore_node" {
  description = "Crea el nodo aislado de restauracion PITR (solo durante el Paso 4)."
  type        = bool
  default     = false
}

variable "pg_instance_type" {
  description = "Tipo de instancia de los nodos de base de datos."
  type        = string
  default     = "t3.small"
}

variable "proxy_instance_type" {
  description = "Tipo de instancia del HAProxy."
  type        = string
  default     = "t3.micro"
}

variable "allow_app_apt" {
  description = "Permite salida 80/443 desde los nodos de aplicacion para instalar el cliente de PostgreSQL (requiere NAT)."
  type        = bool
  default     = true
}

variable "pgbackrest_bucket" {
  description = "Bucket S3 del repositorio de pgBackRest (salida pgbackrest_bucket de bootstrap)."
  type        = string
}

variable "pgbackrest_repo_path" {
  description = "Ruta del repositorio dentro del bucket. Cambiela si recrea el cluster desde cero."
  type        = string
  default     = "/logiandes/dev"
}

variable "config_dir" {
  description = "Ruta de la carpeta data/ del repositorio (plantillas y scripts)."
  type        = string
}

variable "cloud_init_template" {
  description = "Ruta de la plantilla cloud-init de la capa de datos."
  type        = string
}

variable "tls" {
  description = "Certificados TLS generados con data/scripts/generar-tls.sh (contenido PEM)."
  type = object({
    ca_cert     = string
    server_cert = string
    server_key  = string
  })
  sensitive = true
}

variable "secrets" {
  description = "Contrasenas de PostgreSQL y Patroni y clave de cifrado de pgBackRest. Se entregan por variables de entorno TF_VAR_*."
  type = object({
    postgres_password    = string
    replication_password = string
    restapi_password     = string
    pgbackrest_cipher    = string
  })
  sensitive = true

  validation {
    condition = alltrue([
      for v in [var.secrets.postgres_password, var.secrets.replication_password, var.secrets.restapi_password, var.secrets.pgbackrest_cipher] :
      can(regex("^[A-Za-z0-9]{24,}$", v))
    ])
    error_message = "Cada secreto debe tener al menos 24 caracteres alfanumericos (genere con: openssl rand -hex 24)."
  }
}
