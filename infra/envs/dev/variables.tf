variable "region" {
  description = "Region de AWS (ADR-0003: us-east-1)."
  type        = string
  default     = "us-east-1"
}

variable "azs" {
  description = "Zonas de disponibilidad para los nodos de aplicacion."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]
}

variable "admin_cidr" {
  description = "IP publica del administrador con mascara /32 (unico origen SSH hacia el bastion)."
  type        = string
}

variable "ssh_public_key_path" {
  description = "Ruta de la clave publica SSH ed25519 del administrador."
  type        = string
  default     = "~/.ssh/logiandes_ed25519.pub"
}

variable "instance_type" {
  description = "Tipo de instancia EC2."
  type        = string
  default     = "t3.micro"
}

variable "nodes_per_zone" {
  description = "Nodos de aplicacion por zona."
  type        = number
  default     = 1
}

variable "tags" {
  description = "Etiquetas comunes aplicadas a todos los recursos."
  type        = map(string)
  default = {
    Project     = "LogiAndes"
    Environment = "dev"
    ManagedBy   = "OpenTofu"
  }
}

# ---------------------------------------------------------------------------
# Tarea 3: capa de datos
# ---------------------------------------------------------------------------
variable "enable_nat_gateway" {
  description = "Activa el NAT Gateway para instalar paquetes en las subredes privadas (tiene costo por hora)."
  type        = bool
  default     = false
}

variable "enable_restore_node" {
  description = "Crea el nodo aislado para la restauracion PITR (Paso 4)."
  type        = bool
  default     = false
}

variable "pgbackrest_bucket" {
  description = "Bucket del repositorio de pgBackRest (salida pgbackrest_bucket de bootstrap)."
  type        = string
}

variable "pgbackrest_repo_path" {
  description = "Ruta del repositorio de pgBackRest dentro del bucket. Cambiela si recrea el cluster desde cero."
  type        = string
  default     = "/logiandes/dev"
}

# Secretos: se entregan como variables de entorno TF_VAR_* desde un archivo fuera del repositorio.
variable "pg_postgres_password" {
  description = "Contrasena del superusuario postgres."
  type        = string
  sensitive   = true
}

variable "pg_replication_password" {
  description = "Contrasena del usuario de replicacion."
  type        = string
  sensitive   = true
}

variable "pg_restapi_password" {
  description = "Contrasena de la API REST de Patroni."
  type        = string
  sensitive   = true
}

variable "pgbackrest_cipher_pass" {
  description = "Clave de cifrado del repositorio de pgBackRest."
  type        = string
  sensitive   = true
}

# ---------------------------------------------------------------------------
# Tarea 4: almacenamiento de objetos
# ---------------------------------------------------------------------------
variable "enable_storage" {
  description = "Crea la VM de almacenamiento de objetos (Silo/MinIO distribuido, KES y OpenBao). Requiere el NAT Gateway."
  type        = bool
  default     = false
}

variable "storage_instance_type" {
  description = "Tipo de instancia del almacenamiento (cuatro nodos Silo, HAProxy, KES y OpenBao; 2 vCPU y 4 GiB). c7i-flex.large es elegible para la capa gratuita; t3.medium no lo es en cuentas con el plan gratuito."
  type        = string
  default     = "c7i-flex.large"
}

# ---------------------------------------------------------------------------
# Tarea 5: mensajeria
# ---------------------------------------------------------------------------
variable "enable_messaging" {
  description = "Crea el cluster RabbitMQ (tres VM) e instala Docker en los nodos de aplicacion."
  type        = bool
  default     = false
}

variable "mq_instance_type" {
  description = "Tipo de instancia de los nodos RabbitMQ (elegible para la capa gratuita)."
  type        = string
  default     = "t3.small"
}

# ---------------------------------------------------------------------------
# Tarea 6: Kubernetes (k3s), Istio, Keycloak y borde con WAF
# ---------------------------------------------------------------------------
variable "enable_kubernetes" {
  description = "Crea el nodo k3s de la Tarea 6."
  type        = bool
  default     = false
}

variable "k8s_instance_type" {
  description = "Tipo de instancia del nodo k3s (elegible en la capa gratuita de la cuenta)."
  type        = string
  default     = "m7i-flex.large"
}

variable "k3s_version" {
  description = "Version fija de k3s (canal estable; compatible con Istio 1.32)."
  type        = string
  default     = "v1.34.13+k3s1"
}

# --- Tarea 7: escalado automatico ---
variable "enable_k8s_worker" {
  description = "Crea el segundo nodo de Kubernetes (k8s2, agente k3s) en la zona B."
  type        = bool
  default     = false
}

variable "app_instance_type" {
  description = "Tipo de instancia de app-1 y app-2. En la Tarea 7 app-1 ejecuta k6 (hasta 600 usuarios virtuales): c7i-flex.large (2 vCPU, 4 GiB). null = instance_type."
  type        = string
  default     = null
}

# --- Proyecto Final ---
variable "enable_k8s3" {
  description = "Crea el tercer nodo de Kubernetes (k8s3, agente k3s) en la zona B (Proyecto Final)."
  type        = bool
  default     = false
}

variable "enable_borde_nlb" {
  description = "Crea el NLB interno del borde (ADR-0016): 3 replicas del gateway detras de un balanceador."
  type        = bool
  default     = false
}
