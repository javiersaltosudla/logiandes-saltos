output "private_ip" {
  description = "IP privada del nodo k3s."
  value       = aws_instance.k8s.private_ip
}

output "zone" {
  description = "Zona del nodo k3s."
  value       = aws_instance.k8s.availability_zone
}

output "instance_id" {
  description = "ID de instancia del nodo k3s."
  value       = aws_instance.k8s.id
}

output "security_group_id" {
  description = "Security group propio del nodo k3s."
  value       = aws_security_group.k8s.id
}

output "worker_private_ips" {
  description = "IP privada de cada nodo worker (Tarea 7)."
  value       = { for k, w in aws_instance.worker : k => w.private_ip }
}
