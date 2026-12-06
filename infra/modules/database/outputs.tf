output "pg_private_ips" {
  description = "IP privada de cada nodo de PostgreSQL."
  value       = { for n, i in aws_instance.pg : n => i.private_ip }
}

output "pg_instance_ids" {
  description = "ID de instancia de cada nodo de PostgreSQL."
  value       = { for n, i in aws_instance.pg : n => i.id }
}

output "pg_zones" {
  description = "Zona de cada nodo de PostgreSQL."
  value       = { for n, i in aws_instance.pg : n => i.availability_zone }
}

output "proxy_ip" {
  description = "IP del HAProxy."
  value       = aws_instance.proxy.private_ip
}

output "restore_ip" {
  description = "IP del nodo de restauracion (vacio si no existe)."
  value       = try(aws_instance.restore[0].private_ip, "")
}

output "pg_security_group_id" {
  description = "Security group de los nodos de PostgreSQL."
  value       = aws_security_group.pg.id
}

output "restore_security_group_id" {
  description = "Security group del nodo aislado de restauracion (Tarea 4: acceso al almacenamiento de objetos)."
  value       = aws_security_group.restore.id
}
