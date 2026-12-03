output "state_bucket" {
  description = "Nombre del bucket de estado; copielo en envs/dev/backend.tf."
  value       = aws_s3_bucket.tfstate.bucket
}

output "pgbackrest_bucket" {
  description = "Bucket del repositorio de pgBackRest; copielo en envs/dev/terraform.tfvars (pgbackrest_bucket)."
  value       = aws_s3_bucket.pgbackrest.bucket
}
