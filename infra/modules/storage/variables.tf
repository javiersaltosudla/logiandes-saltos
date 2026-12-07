variable "name" {
  description = "Prefijo de nombres de los recursos."
  type        = string
}

variable "vpc_id" {
  description = "ID de la VPC."
  type        = string
}

variable "subnet_id" {
  description = "Subred de datos donde se crea la VM de almacenamiento."
  type        = string
}

variable "private_ip" {
  description = "IP privada fija de la VM de almacenamiento (la usan pgBackRest y el certificado TLS)."
  type        = string
}

variable "instance_type" {
  description = "Tipo de instancia (4 nodos Silo, HAProxy, KES y OpenBao en contenedores; 4 GiB de RAM)."
  type        = string
  default     = "c7i-flex.large"
}

variable "root_volume_gb" {
  description = "Tamano del disco del sistema (Docker, imagenes y datos persistentes de OpenBao)."
  type        = number
  default     = 30
}

variable "data_volume_count" {
  description = "Numero de unidades EBS de datos (una por nodo de almacenamiento; minimo 4)."
  type        = number
  default     = 4

  validation {
    condition     = var.data_volume_count >= 4 && var.data_volume_count <= 6
    error_message = "Se necesitan entre 4 y 6 unidades para el codigo de borrado."
  }
}

variable "data_volume_gb" {
  description = "Tamano de cada unidad de datos en GiB."
  type        = number
  default     = 8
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
  description = "Security groups que pueden usar la API S3 (puerto 9000): nombre => ID."
  type        = map(string)
}

variable "cloud_init_template" {
  description = "Ruta de la plantilla de cloud-init de la VM de almacenamiento."
  type        = string
}

variable "s3_port" {
  description = "Puerto de la API S3 publicado por el HAProxy del almacenamiento."
  type        = number
  default     = 9000
}
