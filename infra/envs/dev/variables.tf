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
