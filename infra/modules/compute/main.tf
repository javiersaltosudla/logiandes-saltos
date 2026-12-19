# Imagen base: Ubuntu Server 24.04 LTS publicada por Canonical (cuenta 099720109477).
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

locals {
  zonas = sort(keys(var.app_subnet_ids))

  # Un mapa app-N => {zona, subred}. Con 1 nodo por zona: app-1 en la primera zona, app-2 en la segunda.
  nodes = merge([
    for zi, az in local.zonas : {
      for n in range(var.nodes_per_zone) :
      "app-${zi + 1 + n * length(local.zonas)}" => {
        az        = az
        subnet_id = var.app_subnet_ids[az]
      }
    }
  ]...)
}

# ---------------------------------------------------------------------------
# Nodos de aplicacion (sin IP publica, en subredes privadas de zonas distintas)
# ---------------------------------------------------------------------------
resource "aws_instance" "app" {
  for_each = local.nodes

  ami                         = data.aws_ami.ubuntu.id
  instance_type               = coalesce(var.app_instance_type, var.instance_type)
  subnet_id                   = each.value.subnet_id
  vpc_security_group_ids      = [var.app_sg_id]
  associate_public_ip_address = false

  user_data = templatefile(var.cloud_init_template, {
    is_app         = true
    node_name      = "nodo-${each.key}-${each.value.az}"
    app_port       = var.app_port
    ssh_public_key = var.ssh_public_key
    app_docker     = var.app_docker
  })
  user_data_replace_on_change = true

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required" # IMDSv2 obligatorio
  }

  root_block_device {
    encrypted   = true
    volume_type = "gp3"
    volume_size = 8
  }

  tags = { Name = "${var.name}-${each.key}", Role = "app", Zone = each.value.az }

  # Tarea 7: una imagen nueva de Ubuntu no debe recrear la VM (cambiaria IP y estado).
  lifecycle {
    ignore_changes = [ami]
  }
}

# ---------------------------------------------------------------------------
# Bastion: unica maquina con SSH expuesto (solo desde la IP del administrador)
# ---------------------------------------------------------------------------
resource "aws_instance" "bastion" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.instance_type
  subnet_id                   = var.public_subnet_ids[0]
  vpc_security_group_ids      = [var.bastion_sg_id]
  associate_public_ip_address = true

  user_data = templatefile(var.cloud_init_template, {
    is_app         = false
    node_name      = "bastion"
    app_port       = var.app_port
    ssh_public_key = var.ssh_public_key
    app_docker     = false
  })
  user_data_replace_on_change = true

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  root_block_device {
    encrypted   = true
    volume_type = "gp3"
    volume_size = 8
  }

  tags = { Name = "${var.name}-bastion", Role = "bastion" }

  # Tarea 7: una imagen nueva de Ubuntu no debe recrear la VM (cambiaria IP y estado).
  lifecycle {
    ignore_changes = [ami]
  }
}

# ---------------------------------------------------------------------------
# Balanceador de aplicaciones con health checks
# ---------------------------------------------------------------------------
resource "aws_lb" "this" {
  name                       = "${var.name}-alb"
  internal                   = false
  load_balancer_type         = "application"
  security_groups            = [var.lb_sg_id]
  subnets                    = var.public_subnet_ids
  drop_invalid_header_fields = true

  tags = { Name = "${var.name}-alb" }
}

resource "aws_lb_target_group" "app" {
  name                 = "${var.name}-tg"
  port                 = var.app_port
  protocol             = "HTTP"
  vpc_id               = var.vpc_id
  target_type          = "instance"
  deregistration_delay = 10

  health_check {
    enabled             = true
    protocol            = "HTTP"
    port                = "traffic-port"
    path                = var.health_check.path
    matcher             = "200"
    interval            = var.health_check.interval
    timeout             = var.health_check.timeout
    healthy_threshold   = var.health_check.healthy_threshold
    unhealthy_threshold = var.health_check.unhealthy_threshold
  }

  tags = { Name = "${var.name}-tg" }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}

resource "aws_lb_target_group_attachment" "app" {
  for_each = aws_instance.app

  target_group_arn = aws_lb_target_group.app.arn
  target_id        = each.value.id
  port             = var.app_port
}
