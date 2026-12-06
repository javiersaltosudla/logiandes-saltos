locals {
  web_ports = { http = 80, https = 443 }
}

resource "aws_security_group" "storage" {
  name        = "${var.name}-storage"
  description = "Almacenamiento de objetos Silo KES OpenBao"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.name}-storage"
  }
}

# API S3 (HAProxy en modo TCP -> nodos Silo; TLS de extremo a extremo) solo desde los clientes autorizados.
resource "aws_vpc_security_group_ingress_rule" "s3_from_clients" {
  for_each = var.client_sg_ids

  security_group_id            = aws_security_group.storage.id
  description                  = "API S3 desde ${each.key}"
  referenced_security_group_id = each.value
  ip_protocol                  = "tcp"
  from_port                    = var.s3_port
  to_port                      = var.s3_port
}

resource "aws_vpc_security_group_egress_rule" "clients_to_s3" {
  for_each = var.client_sg_ids

  security_group_id            = each.value
  description                  = "API S3 hacia el almacenamiento"
  referenced_security_group_id = aws_security_group.storage.id
  ip_protocol                  = "tcp"
  from_port                    = var.s3_port
  to_port                      = var.s3_port
}

# SSH solo desde el bastion.
resource "aws_vpc_security_group_ingress_rule" "ssh_from_bastion" {
  security_group_id            = aws_security_group.storage.id
  description                  = "SSH desde el bastion"
  referenced_security_group_id = var.bastion_sg_id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

resource "aws_vpc_security_group_egress_rule" "bastion_to_storage" {
  security_group_id            = var.bastion_sg_id
  description                  = "SSH hacia el almacenamiento"
  referenced_security_group_id = aws_security_group.storage.id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

# Salida web para paquetes e imagenes de contenedor (por el NAT Gateway).
resource "aws_vpc_security_group_egress_rule" "storage_web" {
  for_each = local.web_ports

  security_group_id = aws_security_group.storage.id
  description       = "Salida web puerto ${each.value}"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = each.value
  to_port           = each.value
}
