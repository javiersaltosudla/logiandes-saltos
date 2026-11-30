# Estado remoto en S3 con bloqueo nativo (use_lockfile, OpenTofu >= 1.10).
# Reemplace el nombre del bucket por el valor de la salida "state_bucket" del directorio bootstrap.
# El cifrado del estado en el cliente esta en encryption.tofu.
terraform {
  backend "s3" {
    bucket       = "logiandes-tfstate-412086044927"
    key          = "dev/infra.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
