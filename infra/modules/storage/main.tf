# Modulo storage (Tarea 4): VM de almacenamiento de objetos en la subred de datos.
# La VM solo prepara el sistema (Docker y cuatro unidades EBS). El cluster (cuatro nodos
# Silo/MinIO, HAProxy, KES y OpenBao) se levanta con Docker Compose desde la carpeta storage/
# del repositorio. Ningun secreto viaja en user_data ni queda en el estado de OpenTofu.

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

locals {
  # Una unidad EBS por nodo de almacenamiento: /dev/sdf, /dev/sdg, /dev/sdh, /dev/sdi.
  device_names = slice(["/dev/sdf", "/dev/sdg", "/dev/sdh", "/dev/sdi", "/dev/sdj", "/dev/sdk"], 0, var.data_volume_count)
}

resource "aws_instance" "storage" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  subnet_id              = var.subnet_id
  private_ip             = var.private_ip
  vpc_security_group_ids = [aws_security_group.storage.id]

  user_data = templatefile(var.cloud_init_template, {
    hostname       = "storage"
    ssh_public_key = var.ssh_public_key
    disk_count     = var.data_volume_count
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

  # Unidades de datos del cluster (una por nodo). Cifradas con la clave de EBS de la cuenta;
  # el cifrado de los objetos lo hace MinIO con claves guardadas en OpenBao (SSE-KMS).
  dynamic "ebs_block_device" {
    for_each = local.device_names
    content {
      device_name           = ebs_block_device.value
      volume_type           = "gp3"
      volume_size           = var.data_volume_gb
      encrypted             = true
      delete_on_termination = true
    }
  }

  tags = {
    Name      = "${var.name}-storage"
    Component = "almacenamiento-objetos"
  }

  lifecycle {
    ignore_changes = [ami, user_data]
  }
}
