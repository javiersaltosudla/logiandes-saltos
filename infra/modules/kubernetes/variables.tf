variable "name" {
  description = "Prefijo de nombres de los recursos."
  type        = string
}

variable "vpc_id" {
  description = "ID de la VPC."
  type        = string
}

variable "hostname" {
  description = "Nombre del nodo k3s."
  type        = string
  default     = "k8s1"
}

variable "az" {
  description = "Zona de disponibilidad del nodo."
  type        = string
}

variable "subnet_id" {
  description = "Subred de aplicacion (privada) donde se crea el nodo."
  type        = string
}

variable "private_ip" {
  description = "IP privada fija del nodo (la usan el tunel SSH y la configuracion de Istio)."
  type        = string
}

variable "instance_type" {
  description = "Tipo de instancia. k3s, Istio, Keycloak, el borde y once pods de servicio caben en 8 GiB."
  type        = string
  default     = "m7i-flex.large"
}

variable "root_volume_gb" {
  description = "Tamano del disco (sistema, k3s e imagenes de contenedor)."
  type        = number
  default     = 30
}

variable "k3s_version" {
  description = "Version fija de k3s (canal estable)."
  type        = string
}

variable "nodeport_https" {
  description = "NodePort del borde HTTPS (Service del gateway)."
  type        = number
  default     = 30443
}

variable "ssh_public_key" {
  description = "Llave publica SSH (ed25519) del usuario deploy."
  type        = string
}

variable "app_sg_id" {
  description = "Security group de aplicacion (Tarea 2): acceso a PostgreSQL, RabbitMQ y SSH desde el bastion."
  type        = string
}

variable "bastion_sg_id" {
  description = "Security group del bastion (unico origen de la API y del borde)."
  type        = string
}

variable "cloud_init_template" {
  description = "Ruta de la plantilla de cloud-init del nodo."
  type        = string
}

# --- Tarea 7 ---
variable "workers" {
  description = "Nodos worker (agentes k3s): nombre => zona, subred e IP privada fija. Vacio = solo el servidor."
  type = map(object({
    az         = string
    subnet_id  = string
    private_ip = string
  }))
  default = {}
}

variable "agent_cloud_init_template" {
  description = "Plantilla cloud-init de los agentes k3s (obligatoria si hay workers)."
  type        = string
  default     = ""
}

variable "acceso_rabbitmq" {
  description = "Si es true, los nodos pueden leer la API HTTPS de RabbitMQ (15671, KEDA) y sus metricas (15692, Prometheus)."
  type        = bool
  default     = false
}

variable "mq_sg_id" {
  description = "Security group de RabbitMQ (Tarea 5). Obligatorio si acceso_rabbitmq = true."
  type        = string
  default     = null
}

# --- Proyecto Final ---
variable "borde_nlb" {
  description = "Si es true, crea el NLB interno del borde (ADR-0016) con los nodos k3s como destinos."
  type        = bool
  default     = false
}

variable "borde_nlb_mapeo" {
  description = "Una entrada por zona: subred de aplicacion e IP privada fija del NLB en esa subred."
  type = map(object({
    subnet_id = string
    ip        = string
  }))
  default = {}
}

variable "borde_nlb_clientes" {
  description = <<-EOT
    Redes de los clientes del borde a traves del NLB (bastion y app-1). El NLB conserva la IP del cliente,
    asi que el nodo ve llegar la conexion desde esas redes y no desde el NLB: la regla debe ser por CIDR
    (las reglas que referencian el security group del cliente no aplican al trafico que pasa por el NLB).
  EOT
  type    = list(string)
  default = []
}

variable "nodeport_salud_borde" {
  description = "healthCheckNodePort del Service gateway (k8s/borde/gateway.yaml): /healthz de kube-proxy para el NLB."
  type        = number
  default     = 30444
}
