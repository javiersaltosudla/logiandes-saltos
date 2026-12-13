# ---------------------------------------------------------------------------
# Firewall propio del nodo k3s. Todo lo que no figura aqui queda denegado.
#   Bastion --6443 (API de Kubernetes)--> nodo      (kubectl e istioctl por tunel SSH)
#   Bastion --30443 (borde HTTPS, NodePort)--> nodo (pruebas por tunel SSH; no hay acceso publico)
#   Nodo --80/443--> Internet por el NAT Gateway    (k3s, Istio, Keycloak, CRS e imagenes)
# PostgreSQL (5432 al HAProxy), RabbitMQ (5671) y SSH desde el bastion los aporta el security
# group de aplicacion, que el nodo tambien lleva.
# ---------------------------------------------------------------------------
resource "aws_security_group" "k8s" {
  name        = "${var.name}-k8s-sg"
  description = "Nodo k3s - API y borde HTTPS solo desde el bastion"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-k8s-sg" }
}

locals {
  desde_bastion = {
    api   = { port = 6443, desc = "API de Kubernetes" }
    borde = { port = var.nodeport_https, desc = "Borde HTTPS (Nginx con ModSecurity)" }
  }
  web_ports = { http = 80, https = 443 }
}

resource "aws_vpc_security_group_ingress_rule" "desde_bastion" {
  for_each = local.desde_bastion

  security_group_id            = aws_security_group.k8s.id
  description                  = "${each.value.desc} desde el bastion"
  referenced_security_group_id = var.bastion_sg_id
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
}

resource "aws_vpc_security_group_egress_rule" "bastion_hacia_k8s" {
  for_each = local.desde_bastion

  security_group_id            = var.bastion_sg_id
  description                  = "${each.value.desc} hacia el nodo k3s"
  referenced_security_group_id = aws_security_group.k8s.id
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
}

resource "aws_vpc_security_group_egress_rule" "k8s_web" {
  for_each = local.web_ports

  security_group_id = aws_security_group.k8s.id
  description       = "Salida web puerto ${each.value} (k3s, Istio e imagenes)"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = each.value
  to_port           = each.value
}
