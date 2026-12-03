variable "name" {
  description = "Prefijo para nombrar los recursos (por ejemplo, logiandes-dev)."
  type        = string
}

variable "vpc_cidr" {
  description = "Bloque CIDR de la VPC."
  type        = string
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr debe ser un bloque CIDR valido."
  }
}

variable "azs" {
  description = "Zonas de disponibilidad a utilizar (al menos dos)."
  type        = list(string)

  validation {
    condition     = length(var.azs) >= 2
    error_message = "Use al menos dos zonas de disponibilidad."
  }
}

variable "public_subnet_cidrs" {
  description = "CIDR de las subredes publicas, una por zona y en el mismo orden que azs."
  type        = list(string)

  validation {
    condition     = length(var.public_subnet_cidrs) >= 2
    error_message = "El balanceador requiere al menos dos subredes publicas."
  }
}

variable "app_subnet_cidrs" {
  description = "CIDR de las subredes privadas de aplicacion, una por zona y en el mismo orden que azs."
  type        = list(string)

  validation {
    condition     = length(var.app_subnet_cidrs) >= 2
    error_message = "Defina al menos dos subredes de aplicacion."
  }
}

variable "data_subnet_cidrs" {
  description = "CIDR de las subredes de datos (sin salida a Internet), asignadas a las zonas en el orden de azs."
  type        = list(string)

  validation {
    condition     = length(var.data_subnet_cidrs) >= 1
    error_message = "Defina al menos una subred de datos."
  }
}

variable "admin_cidr" {
  description = "IP publica del administrador en formato /32; es el unico origen permitido hacia el bastion."
  type        = string

  validation {
    condition     = can(cidrhost(var.admin_cidr, 0)) && endswith(var.admin_cidr, "/32")
    error_message = "admin_cidr debe ser una unica direccion IP con mascara /32."
  }
}

variable "app_port" {
  description = "Puerto en el que escuchan los nodos de aplicacion."
  type        = number
  default     = 8080
}

variable "db_port" {
  description = "Puerto reservado para PostgreSQL en la subred de datos (Tarea 3)."
  type        = number
  default     = 5432
}

variable "enable_nat_gateway" {
  description = "Crea un NAT Gateway para que las subredes privadas instalen paquetes (Tarea 3). Tiene costo por hora."
  type        = bool
  default     = false
}

variable "region" {
  description = "Region de la VPC; se usa para el nombre del servicio del endpoint de S3."
  type        = string
  default     = "us-east-1"
}
