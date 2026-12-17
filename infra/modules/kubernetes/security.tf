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

# ---------------------------------------------------------------------------
# Tarea 7
#   Nodo <--todo--> nodo (mismo k8s-sg): el agente se une al servidor (6443), la red de pods viaja en
#     VXLAN de flannel (UDP 8472), el servidor y Prometheus leen el kubelet (10250) y la API de
#     Kubernetes llega a los servidores de metricas que corren en el otro nodo (adaptador y KEDA).
#   app-1 --30443--> nodos: el generador de carga k6 llega al borde sin tunel (security group de
#     aplicacion; el borde aplica TLS, WAF y JWT como a cualquier cliente).
#   Nodos --15671/15692--> RabbitMQ: KEDA lee la longitud de las colas (API HTTPS de administracion)
#     y Prometheus lee las metricas (15692).
# ---------------------------------------------------------------------------
resource "aws_vpc_security_group_ingress_rule" "entre_nodos" {
  security_group_id            = aws_security_group.k8s.id
  description                  = "Trafico entre nodos k3s (API, kubelet, VXLAN de flannel)"
  referenced_security_group_id = aws_security_group.k8s.id
  ip_protocol                  = "-1"
}

resource "aws_vpc_security_group_egress_rule" "entre_nodos" {
  security_group_id            = aws_security_group.k8s.id
  description                  = "Trafico entre nodos k3s (API, kubelet, VXLAN de flannel)"
  referenced_security_group_id = aws_security_group.k8s.id
  ip_protocol                  = "-1"
}

resource "aws_vpc_security_group_ingress_rule" "borde_desde_generador" {
  security_group_id            = aws_security_group.k8s.id
  description                  = "Borde HTTPS desde los nodos de aplicacion (generador de carga k6)"
  referenced_security_group_id = var.app_sg_id
  ip_protocol                  = "tcp"
  from_port                    = var.nodeport_https
  to_port                      = var.nodeport_https
}

resource "aws_vpc_security_group_egress_rule" "generador_hacia_borde" {
  security_group_id            = var.app_sg_id
  description                  = "Generador de carga k6 hacia el borde HTTPS de k3s"
  referenced_security_group_id = aws_security_group.k8s.id
  ip_protocol                  = "tcp"
  from_port                    = var.nodeport_https
  to_port                      = var.nodeport_https
}

locals {
  # Las claves del for_each deben conocerse al planificar: dependen de var.acceso_rabbitmq (un booleano
  # de configuracion), no del ID del security group, que recien existe despues del apply.
  puertos_rabbitmq = {
    api      = { port = 15671, desc = "API HTTPS de RabbitMQ (KEDA)" }
    metricas = { port = 15692, desc = "Metricas de RabbitMQ (Prometheus)" }
  }
  hacia_rabbitmq = { for k, v in local.puertos_rabbitmq : k => v if var.acceso_rabbitmq }
}

resource "aws_vpc_security_group_egress_rule" "k8s_hacia_rabbitmq" {
  for_each = local.hacia_rabbitmq

  security_group_id            = aws_security_group.k8s.id
  description                  = "${each.value.desc} desde los nodos k3s"
  referenced_security_group_id = var.mq_sg_id
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
}

resource "aws_vpc_security_group_ingress_rule" "rabbitmq_desde_k8s" {
  for_each = local.hacia_rabbitmq

  security_group_id            = var.mq_sg_id
  description                  = "${each.value.desc} desde los nodos k3s"
  referenced_security_group_id = aws_security_group.k8s.id
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
}
