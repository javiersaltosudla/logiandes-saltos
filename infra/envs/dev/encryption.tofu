# Cifrado del estado en el cliente (exclusivo de OpenTofu).
# Se usa la extension .tofu para que solo OpenTofu lea este archivo
# (TFLint y Terraform lo ignoran).
# La frase de paso se entrega con la variable de entorno TF_VAR_state_passphrase; nunca se versiona.

variable "state_passphrase" {
  description = "Frase de paso para cifrar el estado (minimo 16 caracteres)."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.state_passphrase) >= 16
    error_message = "La frase de paso debe tener al menos 16 caracteres."
  }
}

terraform {
  encryption {
    key_provider "pbkdf2" "clave" {
      passphrase = var.state_passphrase
    }

    method "aes_gcm" "cifrado" {
      keys = key_provider.pbkdf2.clave
    }

    state {
      method   = method.aes_gcm.cifrado
      enforced = true
    }
  }
}
