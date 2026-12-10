# Modulo messaging (Tarea 5): cluster RabbitMQ de tres nodos en las subredes de datos.
# Cada VM solo prepara el sistema (Docker, carpetas y nombres de los nodos). RabbitMQ 4.x se
# levanta con Docker Compose desde la carpeta messaging/ del repositorio: la cookie de Erlang,
# las contrasenas y las llaves TLS se copian por SSH y no pasan por user_data ni por el estado.

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_instance" "mq" {
  for_each = var.nodes

  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  subnet_id              = each.value.subnet_id
  private_ip             = each.value.ip
  vpc_security_group_ids = [aws_security_group.mq.id]

  user_data = templatefile(var.cloud_init_template, {
    hostname       = each.key
    ssh_public_key = var.ssh_public_key
    hosts          = { for k, v in var.nodes : k => v.ip }
  })

  metadata_options {
    http_tokens   = "required"
    http_endpoint = "enabled"
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = var.root_volume_gb
    encrypted   = true
  }

  tags = {
    Name      = "${var.name}-${each.key}"
    Component = "mensajeria"
    Zone      = each.value.az
  }

  lifecycle {
    ignore_changes = [ami, user_data]
  }
}
