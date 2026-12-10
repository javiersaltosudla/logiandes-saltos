# ---------------------------------------------------------------------------
# Firewall de la mensajeria. Todo lo que no figura aqui queda denegado.
#   App (Tarea 2) --5671 (AMQP con TLS)--> nodos RabbitMQ
#   Nodos <-> nodos: 4369 (epmd), 25672 (distribucion de Erlang), 35672-35682 (herramientas CLI)
#                    y 15692 (metricas de Prometheus, que corre en mq1)
#   Bastion --22--> nodos. La consola (15671) solo escucha en la VM y se usa por tunel SSH.
# ---------------------------------------------------------------------------
resource "aws_security_group" "mq" {
  name        = "${var.name}-mq-sg"
  description = "Cluster RabbitMQ"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-mq-sg" }
}

locals {
  internal_ports = {
    epmd       = { from = 4369, to = 4369, desc = "epmd" }
    erlang     = { from = 25672, to = 25672, desc = "Distribucion de Erlang" }
    cli        = { from = 35672, to = 35682, desc = "Herramientas CLI" }
    prometheus = { from = 15692, to = 15692, desc = "Metricas Prometheus" }
  }
  web_ports = { http = 80, https = 443 }
}

resource "aws_vpc_security_group_ingress_rule" "mq_internal" {
  for_each = local.internal_ports

  security_group_id            = aws_security_group.mq.id
  description                  = "${each.value.desc} entre nodos"
  referenced_security_group_id = aws_security_group.mq.id
  ip_protocol                  = "tcp"
  from_port                    = each.value.from
  to_port                      = each.value.to
}

resource "aws_vpc_security_group_egress_rule" "mq_internal" {
  for_each = local.internal_ports

  security_group_id            = aws_security_group.mq.id
  description                  = "${each.value.desc} entre nodos"
  referenced_security_group_id = aws_security_group.mq.id
  ip_protocol                  = "tcp"
  from_port                    = each.value.from
  to_port                      = each.value.to
}

# AMQP con TLS solo desde los clientes autorizados (servicios de la subred de aplicacion).
resource "aws_vpc_security_group_ingress_rule" "amqps_from_clients" {
  for_each = var.client_sg_ids

  security_group_id            = aws_security_group.mq.id
  description                  = "AMQPS desde ${each.key}"
  referenced_security_group_id = each.value
  ip_protocol                  = "tcp"
  from_port                    = var.amqps_port
  to_port                      = var.amqps_port
}

resource "aws_vpc_security_group_egress_rule" "clients_to_amqps" {
  for_each = var.client_sg_ids

  security_group_id            = each.value
  description                  = "AMQPS hacia RabbitMQ"
  referenced_security_group_id = aws_security_group.mq.id
  ip_protocol                  = "tcp"
  from_port                    = var.amqps_port
  to_port                      = var.amqps_port
}

# SSH solo desde el bastion (ADR-0005).
resource "aws_vpc_security_group_ingress_rule" "ssh_from_bastion" {
  security_group_id            = aws_security_group.mq.id
  description                  = "SSH desde el bastion"
  referenced_security_group_id = var.bastion_sg_id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

resource "aws_vpc_security_group_egress_rule" "bastion_to_mq" {
  security_group_id            = var.bastion_sg_id
  description                  = "SSH hacia RabbitMQ"
  referenced_security_group_id = aws_security_group.mq.id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

# Salida web para paquetes e imagenes de contenedor (por el NAT Gateway).
resource "aws_vpc_security_group_egress_rule" "mq_web" {
  for_each = local.web_ports

  security_group_id = aws_security_group.mq.id
  description       = "Salida web puerto ${each.value}"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = each.value
  to_port           = each.value
}
