output "state_bucket" {
  description = "Nombre del bucket de estado; copielo en envs/dev/backend.tf."
  value       = aws_s3_bucket.tfstate.bucket
}
