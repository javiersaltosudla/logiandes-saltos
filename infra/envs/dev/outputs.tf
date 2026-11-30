output "lb_url" {
  description = "URL publica del balanceador."
  value       = "http://${module.compute.lb_dns_name}"
}

output "lb_dns_name" {
  description = "Nombre DNS del balanceador (para el monitor)."
  value       = module.compute.lb_dns_name
}

output "target_group_arn" {
  description = "ARN del grupo de destinos."
  value       = module.compute.target_group_arn
}

output "bastion_public_ip" {
  description = "IP publica del bastion."
  value       = module.compute.bastion_public_ip
}

output "app_private_ips" {
  description = "IP privada de cada nodo."
  value       = module.compute.app_private_ips
}

output "app_instance_ids" {
  description = "ID de instancia de cada nodo."
  value       = module.compute.app_instance_ids
}

output "app_zones" {
  description = "Zona de cada nodo."
  value       = module.compute.app_zones
}

output "ssh_config" {
  description = "Bloque para ~/.ssh/config con ProxyJump a traves del bastion."
  value       = <<-EOT
    Host logiandes-bastion
      HostName ${module.compute.bastion_public_ip}
      User deploy
      IdentityFile ${trimsuffix(var.ssh_public_key_path, ".pub")}
      IdentitiesOnly yes
      StrictHostKeyChecking accept-new
    %{for k, ip in module.compute.app_private_ips~}
    Host logiandes-${k}
      HostName ${ip}
      User deploy
      IdentityFile ${trimsuffix(var.ssh_public_key_path, ".pub")}
      IdentitiesOnly yes
      StrictHostKeyChecking accept-new
      ProxyJump logiandes-bastion
    %{endfor~}
  EOT
}
