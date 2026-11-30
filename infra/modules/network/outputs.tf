output "vpc_id" {
  description = "ID de la VPC."
  value       = aws_vpc.this.id
}

output "public_subnet_ids" {
  description = "IDs de las subredes publicas, en el orden de las zonas."
  value       = [for az in var.azs : aws_subnet.public[az].id]
}

output "app_subnet_ids" {
  description = "Mapa zona => ID de la subred privada de aplicacion."
  value       = { for az, s in aws_subnet.app : az => s.id }
}

output "data_subnet_ids" {
  description = "Mapa zona => ID de la subred de datos."
  value       = { for az, s in aws_subnet.data : az => s.id }
}

output "lb_sg_id" {
  description = "Security group del balanceador."
  value       = aws_security_group.lb.id
}

output "bastion_sg_id" {
  description = "Security group del bastion."
  value       = aws_security_group.bastion.id
}

output "app_sg_id" {
  description = "Security group de los nodos de aplicacion."
  value       = aws_security_group.app.id
}

output "data_sg_id" {
  description = "Security group reservado para la capa de datos (Tarea 3)."
  value       = aws_security_group.data.id
}
