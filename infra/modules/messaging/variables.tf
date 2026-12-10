variable "name" {
  description = "Prefijo de nombres de los recursos."
  type        = string
}

variable "vpc_id" {
  description = "ID de la VPC."
  type        = string
}

variable "nodes" {
  description = "Nodos del cluster: nombre (hostname) => zona, IP privada fija y subred."
  type = map(object({
    az        = string
    ip        = string
    subnet_id = string
  }))

  validation {
    condition     = length(var.nodes) == 3
    error_message = "El cluster de la Tarea 5 tiene exactamente tres nodos (quorum de 2)."
  }
}

variable "instance_type" {
  description = "Tipo de instancia de cada nodo (2 GiB de RAM bastan para el laboratorio)."
  type        = string
  default     = "t3.small"
}

variable "root_volume_gb" {
  description = "Tamano del disco (sistema, Docker y datos de RabbitMQ)."
  type        = number
  default     = 20
}

variable "ssh_public_key" {
  description = "Llave publica SSH (ed25519) del usuario deploy."
  type        = string
}

variable "bastion_sg_id" {
  description = "Security group del bastion (unico origen de SSH)."
  type        = string
}

variable "client_sg_ids" {
  description = "Security groups que pueden conectarse por AMQPS (puerto 5671): nombre => ID."
  type        = map(string)
}

variable "cloud_init_template" {
  description = "Ruta de la plantilla de cloud-init de los nodos."
  type        = string
}

variable "amqps_port" {
  description = "Puerto AMQP 0-9-1 con TLS."
  type        = number
  default     = 5671
}
