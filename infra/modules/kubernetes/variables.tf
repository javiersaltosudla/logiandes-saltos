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
