# ---------------------------------------------------------------------------
# Proyecto Final (ADR-0016): NLB interno delante del borde.
# En la Tarea 7 el borde era una sola replica fija en k8s1 y todo el trafico entraba por el NodePort de
# ese nodo: k8s1 llegaba al 100 % de CPU y era un punto unico de falla. Ahora el gateway corre en los
# tres nodos y este Network Load Balancer interno (sin acceso desde Internet) reparte las conexiones:
#   - IP privada fija en cada zona (subnet_mapping): el tunel SSH y el /etc/hosts de app-1 la usan;
#   - destino de tipo instancia y NodePort 30443: el NLB conserva la IP del cliente (la limitacion de
#     tasa por IP del borde sigue funcionando y app-1 sigue exenta);
#   - balanceo entre zonas activado: una IP del NLB llega a los nodos de las dos zonas;
#   - comprobacion de salud TCP al NodePort: con externalTrafficPolicy Local, un nodo sin replica del
#     gateway no acepta la conexion y el NLB deja de enviarle trafico (2 fallas x 10 s).
# ---------------------------------------------------------------------------
locals {
  borde_nodos = var.borde_nlb ? merge(
    { (var.hostname) = aws_instance.k8s.id },
    { for k, w in aws_instance.worker : k => w.id }
  ) : {}
  borde_ips = [for m in values(var.borde_nlb_mapeo) : "${m.ip}/32"]
}

resource "aws_lb" "borde" {
  count = var.borde_nlb ? 1 : 0

  name                             = "${var.name}-borde"
  load_balancer_type               = "network"
  internal                         = true
  enable_cross_zone_load_balancing = true

  dynamic "subnet_mapping" {
    for_each = var.borde_nlb_mapeo
    content {
      subnet_id            = subnet_mapping.value.subnet_id
      private_ipv4_address = subnet_mapping.value.ip
    }
  }

  tags = { Name = "${var.name}-borde", Component = "borde" }
}

resource "aws_lb_target_group" "borde" {
  count = var.borde_nlb ? 1 : 0

  name                 = "${var.name}-borde"
  port                 = var.nodeport_https
  protocol             = "TCP"
  target_type          = "instance"
  vpc_id               = var.vpc_id
  preserve_client_ip   = true
  deregistration_delay = 30

  health_check {
    protocol            = "TCP"
    port                = "traffic-port"
    interval            = 10
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }

  tags = { Name = "${var.name}-borde" }
}

resource "aws_lb_listener" "borde" {
  count = var.borde_nlb ? 1 : 0

  load_balancer_arn = aws_lb.borde[0].arn
  port              = var.nodeport_https
  protocol          = "TCP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.borde[0].arn
  }
}

resource "aws_lb_target_group_attachment" "borde" {
  for_each = local.borde_nodos

  target_group_arn = aws_lb_target_group.borde[0].arn
  target_id        = each.value
  port             = var.nodeport_https
}

# Comprobaciones de salud del NLB (salen de sus IP privadas) hacia el NodePort de los nodos.
resource "aws_vpc_security_group_ingress_rule" "borde_desde_nlb" {
  for_each = var.borde_nlb ? toset(local.borde_ips) : toset([])

  security_group_id = aws_security_group.k8s.id
  description       = "Comprobacion de salud del NLB del borde (${each.value})"
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = var.nodeport_https
  to_port           = var.nodeport_https
}

# Clientes que llegan por el NLB (bastion por el tunel SSH y app-1 con k6 y la sonda de los experimentos).
# El NLB entrega la conexion con la IP ORIGINAL del cliente, por eso se admite por red (CIDR).
resource "aws_vpc_security_group_ingress_rule" "borde_clientes_nlb" {
  for_each = var.borde_nlb ? toset(var.borde_nlb_clientes) : toset([])

  security_group_id = aws_security_group.k8s.id
  description       = "Borde HTTPS por el NLB interno desde ${each.value} (IP del cliente conservada)"
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = var.nodeport_https
  to_port           = var.nodeport_https
}

# El bastion y app-1 abren la conexion hacia la IP del NLB (sus security groups limitan la salida).
resource "aws_vpc_security_group_egress_rule" "bastion_hacia_nlb" {
  for_each = var.borde_nlb ? toset(local.borde_ips) : toset([])

  security_group_id = var.bastion_sg_id
  description       = "Borde HTTPS por el NLB interno (${each.value})"
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = var.nodeport_https
  to_port           = var.nodeport_https
}

resource "aws_vpc_security_group_egress_rule" "aplicacion_hacia_nlb" {
  for_each = var.borde_nlb ? toset(local.borde_ips) : toset([])

  security_group_id = var.app_sg_id
  description       = "Generador de carga k6 hacia el NLB del borde (${each.value})"
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = var.nodeport_https
  to_port           = var.nodeport_https
}
