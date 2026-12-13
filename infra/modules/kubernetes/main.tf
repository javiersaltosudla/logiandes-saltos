# Modulo kubernetes (Tarea 6): nodo k3s en la subred de aplicacion de la zona A.
# El nodo usa DOS security groups:
#   - el de aplicacion (Tarea 2), que ya permite llegar al HAProxy de PostgreSQL (5432) y a
#     RabbitMQ (5671): los pods salen con la IP del nodo, asi que heredan esos permisos;
#   - uno propio (k8s-sg) con la API de Kubernetes (6443) y el borde HTTPS (NodePort 30443),
#     solo desde el bastion, y la salida web para descargar k3s, Istio y las imagenes.
# El borde NO se publica en Internet: se usa con un tunel SSH a traves del bastion (ADR-0005).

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

resource "aws_instance" "k8s" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  subnet_id              = var.subnet_id
  private_ip             = var.private_ip
  vpc_security_group_ids = [var.app_sg_id, aws_security_group.k8s.id]

  user_data = templatefile(var.cloud_init_template, {
    hostname       = var.hostname
    ssh_public_key = var.ssh_public_key
    k3s_version    = var.k3s_version
    node_ip        = var.private_ip
    nodeport_https = var.nodeport_https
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
    Name      = "${var.name}-${var.hostname}"
    Component = "kubernetes"
    Zone      = var.az
  }

  lifecycle {
    ignore_changes = [ami, user_data]
  }
}
