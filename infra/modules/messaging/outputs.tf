output "private_ips" {
  description = "IP privada de cada nodo RabbitMQ."
  value       = { for k, v in aws_instance.mq : k => v.private_ip }
}

output "zones" {
  description = "Zona de cada nodo RabbitMQ."
  value       = { for k, v in aws_instance.mq : k => v.availability_zone }
}

output "instance_ids" {
  description = "ID de instancia de cada nodo RabbitMQ."
  value       = { for k, v in aws_instance.mq : k => v.id }
}

output "security_group_id" {
  description = "Security group de los nodos RabbitMQ."
  value       = aws_security_group.mq.id
}
