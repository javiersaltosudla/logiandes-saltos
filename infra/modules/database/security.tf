# ---------------------------------------------------------------------------
# Firewall de la capa de datos. Todo lo que no figura aqui queda denegado.
#   App (Tarea 2) --5432/5433--> HAProxy (data-sg) --5432 y 8008--> nodos pg
#   Nodos pg <-> nodos pg: 5432 (replicacion y pg_rewind), 8008 (API de Patroni), 2379-2380 (etcd)
#   Bastion --22--> HAProxy, nodos pg y nodo de restauracion
# ---------------------------------------------------------------------------
resource "aws_security_group" "pg" {
  name        = "${var.name}-pg-sg"
  description = "Nodos PostgreSQL Patroni etcd"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-pg-sg" }
}

resource "aws_security_group" "restore" {
  name        = "${var.name}-pgrestore-sg"
  description = "Nodo aislado de restauracion PITR - solo SSH desde el bastion"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-pgrestore-sg" }
}

locals {
  # Puertos entre los nodos del cluster.
  pg_internal_ports = {
    postgres = { from = 5432, to = 5432, desc = "PostgreSQL replicacion y pg_rewind" }
    patroni  = { from = 8008, to = 8008, desc = "API REST de Patroni" }
    etcd     = { from = 2379, to = 2380, desc = "etcd cliente y pares" }
  }

  # Salida para instalar paquetes (por el NAT) y llegar a S3 (por el endpoint).
  web_ports = { http = 80, https = 443 }
}

resource "aws_vpc_security_group_ingress_rule" "pg_internal" {
  for_each = local.pg_internal_ports

  security_group_id            = aws_security_group.pg.id
  description                  = "${each.value.desc} entre nodos"
  referenced_security_group_id = aws_security_group.pg.id
  ip_protocol                  = "tcp"
  from_port                    = each.value.from
  to_port                      = each.value.to
}

resource "aws_vpc_security_group_egress_rule" "pg_internal" {
  for_each = local.pg_internal_ports

  security_group_id            = aws_security_group.pg.id
  description                  = "${each.value.desc} entre nodos"
  referenced_security_group_id = aws_security_group.pg.id
  ip_protocol                  = "tcp"
  from_port                    = each.value.from
  to_port                      = each.value.to
}

# HAProxy -> nodos: PostgreSQL y health check HTTP a la API de Patroni.
resource "aws_vpc_security_group_ingress_rule" "pg_from_proxy" {
  for_each = { postgres = 5432, patroni = 8008 }

  security_group_id            = aws_security_group.pg.id
  description                  = "Desde el HAProxy puerto ${each.value}"
  referenced_security_group_id = var.data_sg_id
  ip_protocol                  = "tcp"
  from_port                    = each.value
  to_port                      = each.value
}

resource "aws_vpc_security_group_egress_rule" "proxy_to_pg" {
  for_each = { postgres = 5432, patroni = 8008 }

  security_group_id            = var.data_sg_id
  description                  = "HAProxy hacia los nodos puerto ${each.value}"
  referenced_security_group_id = aws_security_group.pg.id
  ip_protocol                  = "tcp"
  from_port                    = each.value
  to_port                      = each.value
}

# Aplicacion -> HAProxy: 5432 (lectura-escritura) ya existe desde la Tarea 2; se agrega 5433 (solo lectura).
resource "aws_vpc_security_group_ingress_rule" "proxy_ro_from_app" {
  for_each = toset(var.app_subnet_cidrs)

  security_group_id = var.data_sg_id
  description       = "PostgreSQL solo lectura desde la subred de aplicacion ${each.value}"
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = 5433
  to_port           = 5433
}

resource "aws_vpc_security_group_egress_rule" "app_to_proxy_ro" {
  security_group_id            = var.app_sg_id
  description                  = "PostgreSQL solo lectura hacia el HAProxy"
  referenced_security_group_id = var.data_sg_id
  ip_protocol                  = "tcp"
  from_port                    = 5433
  to_port                      = 5433
}

# Bastion -> capa de datos (22/TCP).
resource "aws_vpc_security_group_egress_rule" "bastion_to_data" {
  for_each = {
    pg      = aws_security_group.pg.id
    proxy   = var.data_sg_id
    restore = aws_security_group.restore.id
  }

  security_group_id            = var.bastion_sg_id
  description                  = "SSH hacia ${each.key}"
  referenced_security_group_id = each.value
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

resource "aws_vpc_security_group_ingress_rule" "data_from_bastion" {
  for_each = {
    pg      = aws_security_group.pg.id
    proxy   = var.data_sg_id
    restore = aws_security_group.restore.id
  }

  security_group_id            = each.value
  description                  = "SSH desde el bastion"
  referenced_security_group_id = var.bastion_sg_id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

# Salida web (paquetes y S3) de los nodos de la capa de datos.
resource "aws_vpc_security_group_egress_rule" "data_web" {
  for_each = {
    for pair in setproduct(["pg", "proxy", "restore"], keys(local.web_ports)) :
    "${pair[0]}-${pair[1]}" => {
      sg   = pair[0] == "pg" ? aws_security_group.pg.id : (pair[0] == "proxy" ? var.data_sg_id : aws_security_group.restore.id)
      port = local.web_ports[pair[1]]
    }
  }

  security_group_id = each.value.sg
  description       = "Salida web puerto ${each.value.port} para paquetes y S3"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = each.value.port
  to_port           = each.value.port
}

# Salida web de los nodos de aplicacion para instalar el cliente de PostgreSQL (opcional).
resource "aws_vpc_security_group_egress_rule" "app_web" {
  for_each = { for k, v in local.web_ports : k => v if var.allow_app_apt }

  security_group_id = var.app_sg_id
  description       = "Salida web puerto ${each.value} para paquetes"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = each.value
  to_port           = each.value
}
