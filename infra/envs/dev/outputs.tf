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

# ---------------------------------------------------------------------------
# Tarea 3: capa de datos
# ---------------------------------------------------------------------------
output "pg_private_ips" {
  description = "IP privada de cada nodo de PostgreSQL."
  value       = module.database.pg_private_ips
}

output "pg_zones" {
  description = "Zona de cada nodo de PostgreSQL."
  value       = module.database.pg_zones
}

output "pg_instance_ids" {
  description = "ID de instancia de cada nodo de PostgreSQL."
  value       = module.database.pg_instance_ids
}

output "pg_endpoint_rw" {
  description = "Punto de acceso de lectura-escritura (siempre el primario)."
  value       = "${module.database.proxy_ip}:5432"
}

output "pg_endpoint_ro" {
  description = "Punto de acceso de solo lectura (replicas)."
  value       = "${module.database.proxy_ip}:5433"
}

output "ssh_config_datos" {
  description = "Bloque para ~/.ssh/config con los nodos de la capa de datos, el almacenamiento, RabbitMQ y el nodo k3s (ProxyJump por el bastion)."
  value       = <<-EOT
    %{for k, ip in merge(module.database.pg_private_ips, { for nombre, ip_nodo in { pgproxy = module.database.proxy_ip, pgrestore = module.database.restore_ip, storage = try(module.storage[0].private_ip, ""), mq1 = try(module.messaging[0].private_ips["mq1"], ""), mq2 = try(module.messaging[0].private_ips["mq2"], ""), mq3 = try(module.messaging[0].private_ips["mq3"], ""), k8s1 = try(module.kubernetes[0].private_ip, ""), k8s2 = try(module.kubernetes[0].worker_private_ips["k8s2"], ""), k8s3 = try(module.kubernetes[0].worker_private_ips["k8s3"], "") } : nombre => ip_nodo if ip_nodo != "" })~}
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

# ---------------------------------------------------------------------------
# Tarea 4: almacenamiento de objetos
# ---------------------------------------------------------------------------
output "storage_private_ip" {
  description = "IP privada de la VM de almacenamiento (vacio si no existe)."
  value       = try(module.storage[0].private_ip, "")
}

output "storage_endpoint" {
  description = "Endpoint S3 del almacenamiento (resolver s3.datos.logiandes.local a la IP privada)."
  value       = var.enable_storage ? "https://s3.datos.logiandes.local:9000" : ""
}

# ---------------------------------------------------------------------------
# Tarea 5: mensajeria
# ---------------------------------------------------------------------------
output "mq_private_ips" {
  description = "IP privada de cada nodo RabbitMQ (vacio si no existe)."
  value       = try(module.messaging[0].private_ips, {})
}

output "mq_zones" {
  description = "Zona de cada nodo RabbitMQ."
  value       = try(module.messaging[0].zones, {})
}

output "mq_instance_ids" {
  description = "ID de instancia de cada nodo RabbitMQ."
  value       = try(module.messaging[0].instance_ids, {})
}

output "amqps_endpoints" {
  description = "Puntos de conexion AMQPS que usan los servicios (lista separada por comas)."
  value       = join(",", [for k in sort(keys(try(module.messaging[0].private_ips, {}))) : "${module.messaging[0].private_ips[k]}:5671"])
}

# ---------------------------------------------------------------------------
# Tarea 6: Kubernetes
# ---------------------------------------------------------------------------
output "k8s_private_ip" {
  description = "IP privada del nodo k3s (vacio si no existe)."
  value       = try(module.kubernetes[0].private_ip, "")
}

output "k8s_worker_ips" {
  description = "Tarea 7: IP privada de cada nodo worker de Kubernetes."
  value       = try(module.kubernetes[0].worker_private_ips, {})
}

output "k8s_tunel" {
  description = "Tunel SSH para kubectl (6443) y para el borde HTTPS (8443 local -> NodePort 30443)."
  value       = var.enable_kubernetes ? "ssh -N -L 6443:${module.kubernetes[0].private_ip}:6443 -L 8443:${var.enable_borde_nlb ? "10.0.11.250" : module.kubernetes[0].private_ip}:30443 logiandes-bastion" : ""
}

# ---------------------------------------------------------------------------
# Proyecto Final: NLB interno del borde
# ---------------------------------------------------------------------------
output "borde_nlb_ips" {
  description = "IP privadas fijas del NLB del borde (tunel SSH y /etc/hosts de app-1)."
  value       = try(module.kubernetes[0].borde_nlb_ips, [])
}
