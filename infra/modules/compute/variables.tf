variable "name" {
  description = "Prefijo para nombrar los recursos (por ejemplo, logiandes-dev)."
  type        = string
}

variable "vpc_id" {
  description = "ID de la VPC donde se crea el grupo de destinos del balanceador."
  type        = string
}

variable "public_subnet_ids" {
  description = "Subredes publicas (al menos dos zonas) para el balanceador; el bastion usa la primera."
  type        = list(string)

  validation {
    condition     = length(var.public_subnet_ids) >= 2
    error_message = "El balanceador de aplicaciones requiere subredes publicas en al menos dos zonas."
  }
}

variable "app_subnet_ids" {
  description = "Mapa zona => ID de subred privada de aplicacion; se crea al menos un nodo por zona."
  type        = map(string)

  validation {
    condition     = length(var.app_subnet_ids) >= 2
    error_message = "Use subredes de aplicacion en al menos dos zonas."
  }
}

variable "lb_sg_id" {
  description = "Security group del balanceador."
  type        = string
}

variable "bastion_sg_id" {
  description = "Security group del bastion."
  type        = string
}

variable "app_sg_id" {
  description = "Security group de los nodos de aplicacion."
  type        = string
}

variable "instance_type" {
  description = "Tipo de instancia EC2 para los nodos y el bastion."
  type        = string
  default     = "t3.micro"
}

variable "app_instance_type" {
  description = "Tarea 7: tipo de instancia solo para los nodos de aplicacion (app-1 ejecuta k6). null = instance_type."
  type        = string
  default     = null
}

variable "nodes_per_zone" {
  description = "Numero de nodos de aplicacion por zona."
  type        = number
  default     = 1

  validation {
    condition     = var.nodes_per_zone >= 1
    error_message = "Debe existir al menos un nodo por zona."
  }
}

variable "ssh_public_key" {
  description = "Clave publica SSH autorizada para el usuario deploy (nunca la clave privada)."
  type        = string

  validation {
    condition     = startswith(var.ssh_public_key, "ssh-ed25519 ")
    error_message = "Use una clave publica ed25519 (debe empezar con ssh-ed25519)."
  }
}

variable "cloud_init_template" {
  description = "Ruta de la plantilla cloud-init que endurece SSH e instala el servicio de prueba."
  type        = string
}

variable "app_port" {
  description = "Puerto del servicio HTTP de prueba en los nodos."
  type        = number
  default     = 8080
}

variable "health_check" {
  description = "Parametros del health check del balanceador."
  type = object({
    path                = string
    interval            = number
    timeout             = number
    healthy_threshold   = number
    unhealthy_threshold = number
  })
  default = {
    path                = "/healthz"
    interval            = 5
    timeout             = 2
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }

  validation {
    condition     = var.health_check.interval * var.health_check.unhealthy_threshold < 30
    error_message = "El balanceador debe poder retirar un nodo caido en menos de 30 s (interval x unhealthy_threshold < 30)."
  }
}

variable "app_docker" {
  description = "Tarea 5: instala Docker y Compose en los nodos de aplicacion (servicios de mensajeria). Cambiarlo reemplaza los nodos."
  type        = bool
  default     = false
}
