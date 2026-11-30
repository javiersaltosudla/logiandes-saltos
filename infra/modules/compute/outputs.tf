output "lb_dns_name" {
  description = "Nombre DNS publico del balanceador."
  value       = aws_lb.this.dns_name
}

output "target_group_arn" {
  description = "ARN del grupo de destinos (para consultar el estado de los health checks)."
  value       = aws_lb_target_group.app.arn
}

output "bastion_public_ip" {
  description = "IP publica del bastion."
  value       = aws_instance.bastion.public_ip
}

output "app_private_ips" {
  description = "Mapa nodo => IP privada."
  value       = { for k, i in aws_instance.app : k => i.private_ip }
}

output "app_instance_ids" {
  description = "Mapa nodo => ID de instancia (para la prueba de falla)."
  value       = { for k, i in aws_instance.app : k => i.id }
}

output "app_zones" {
  description = "Mapa nodo => zona de disponibilidad."
  value       = { for k, i in aws_instance.app : k => i.availability_zone }
}

output "ami_id" {
  description = "AMI de Ubuntu 24.04 utilizada."
  value       = data.aws_ami.ubuntu.id
}
