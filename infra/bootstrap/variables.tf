variable "region" {
  description = "Region del bucket de estado."
  type        = string
  default     = "us-east-1"
}

variable "force_destroy" {
  description = "Permite borrar el bucket con todas sus versiones. Mantener en false hasta cerrar el proyecto."
  type        = bool
  default     = false
}
