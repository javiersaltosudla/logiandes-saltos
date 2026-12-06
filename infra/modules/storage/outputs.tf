output "private_ip" {
  description = "IP privada de la VM de almacenamiento."
  value       = aws_instance.storage.private_ip
}

output "instance_id" {
  description = "ID de la instancia de almacenamiento."
  value       = aws_instance.storage.id
}

output "availability_zone" {
  description = "Zona de la VM de almacenamiento."
  value       = aws_instance.storage.availability_zone
}

output "security_group_id" {
  description = "Security group del almacenamiento."
  value       = aws_security_group.storage.id
}

output "data_volume_count" {
  description = "Numero de unidades de datos conectadas a la VM."
  value       = var.data_volume_count
}
