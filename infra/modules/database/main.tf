# Capa de datos de LogiAndes (Tarea 3): PostgreSQL 16 + Patroni + etcd en tres nodos,
# HAProxy como punto de acceso y pgBackRest hacia S3 con cifrado en el cliente.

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
  pg_ips          = [for n in sort(keys(var.pg_nodes)) : var.pg_nodes[n].ip]
  etcd_hosts      = join(",", [for ip in local.pg_ips : "${ip}:2379"])
  initial_cluster = join(",", [for n in sort(keys(var.pg_nodes)) : "${n}=http://${var.pg_nodes[n].ip}:2380"])
  pg_path         = "/var/lib/postgresql/16/patroni"

  pgbackrest_conf = templatefile("${var.config_dir}/pgbackrest/pgbackrest.conf.tftpl", {
    bucket    = var.pgbackrest_bucket
    region    = var.region
    repo_path = var.pgbackrest_repo_path
    pg_path   = local.pg_path
  })

  # La clave de cifrado del repositorio va en un archivo aparte (conf.d), nunca en Git.
  pgbackrest_cipher = "[global]\nrepo1-cipher-pass=${var.secrets.pgbackrest_cipher}\n"

  haproxy_cfg = templatefile("${var.config_dir}/haproxy/haproxy.cfg.tftpl", {
    nodes = var.pg_nodes
  })

  # Archivos comunes a los nodos que ejecutan PostgreSQL (cluster y nodo de restauracion).
  tls_files = [
    { path = "/etc/logiandes/tls/ca.crt", mode = "0600", content = var.tls.ca_cert },
    { path = "/etc/logiandes/tls/server.crt", mode = "0600", content = var.tls.server_cert },
    { path = "/etc/logiandes/tls/server.key", mode = "0600", content = var.tls.server_key },
    { path = "/etc/logiandes/pgbackrest.conf", mode = "0600", content = local.pgbackrest_conf },
    { path = "/etc/logiandes/cifrado.conf", mode = "0600", content = local.pgbackrest_cipher },
  ]

  bootstrap = { path = "/usr/local/sbin/logiandes-bootstrap.sh", mode = "0755", content = file("${var.config_dir}/scripts/bootstrap-nodo.sh") }

  files_pg = {
    for n, v in var.pg_nodes : n => concat(local.tls_files, [
      local.bootstrap,
      { path = "/etc/logiandes/nodo.env", mode = "0644", content = "ROLE=pg\nNODE_NAME=${n}\nNODE_IP=${v.ip}\n" },
      {
        path = "/etc/logiandes/patroni.yml"
        mode = "0600"
        content = templatefile("${var.config_dir}/patroni/patroni.yml.tftpl", {
          node_name            = n
          node_ip              = v.ip
          etcd_hosts           = local.etcd_hosts
          pg_ips               = local.pg_ips
          proxy_ip             = var.proxy.ip
          pg_path              = local.pg_path
          postgres_password    = var.secrets.postgres_password
          replication_password = var.secrets.replication_password
          restapi_password     = var.secrets.restapi_password
        })
      },
      {
        path = "/etc/systemd/system/logiandes-etcd.service"
        mode = "0644"
        content = templatefile("${var.config_dir}/etcd/logiandes-etcd.service.tftpl", {
          node_name       = n
          node_ip         = v.ip
          initial_cluster = local.initial_cluster
        })
      },
      { path = "/etc/systemd/system/logiandes-patroni.service", mode = "0644", content = file("${var.config_dir}/patroni/logiandes-patroni.service") },
      { path = "/usr/local/bin/logiandes-respaldo.sh", mode = "0755", content = file("${var.config_dir}/scripts/respaldo.sh") },
      { path = "/etc/cron.d/logiandes-pgbackrest", mode = "0644", content = file("${var.config_dir}/pgbackrest/logiandes-pgbackrest.cron") },
      # Tarea 4: repo2 en el almacenamiento S3 compatible (los secretos se ingresan a mano)
      { path = "/usr/local/sbin/logiandes-configurar-repo2.sh", mode = "0755", content = file("${var.config_dir}/scripts/configurar-repo2.sh") },
      { path = "/usr/local/sbin/logiandes-expirar-repo2.sh", mode = "0755", content = file("${var.config_dir}/scripts/expirar-repo2.sh") },
    ])
  }

  files_proxy = [
    local.bootstrap,
    { path = "/etc/logiandes/nodo.env", mode = "0644", content = "ROLE=proxy\nNODE_NAME=pgproxy\nNODE_IP=${var.proxy.ip}\n" },
    { path = "/etc/logiandes/haproxy.cfg", mode = "0644", content = local.haproxy_cfg },
  ]

  files_restore = concat(local.tls_files, [
    local.bootstrap,
    { path = "/etc/logiandes/nodo.env", mode = "0644", content = "ROLE=restore\nNODE_NAME=pgrestore\nNODE_IP=${var.restore_node.ip}\n" },
    { path = "/usr/local/bin/logiandes-restaurar-pitr.sh", mode = "0755", content = file("${var.config_dir}/scripts/restaurar-pitr.sh") },
    { path = "/usr/local/sbin/logiandes-configurar-repo2.sh", mode = "0755", content = file("${var.config_dir}/scripts/configurar-repo2.sh") },
    { path = "/usr/local/sbin/logiandes-restaurar-prueba-repo2.sh", mode = "0755", content = file("${var.config_dir}/scripts/restaurar-prueba-repo2.sh") },
  ])
}

# ---------------------------------------------------------------------------
# Identidad de las instancias: pgBackRest obtiene credenciales temporales del rol
# (repo1-s3-key-type=auto), de modo que no hay llaves de acceso en archivos.
# ---------------------------------------------------------------------------
resource "aws_iam_role" "pgbackrest" {
  name = "${var.name}-pgbackrest"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "pgbackrest" {
  name = "acceso-repositorio-pgbackrest"
  role = aws_iam_role.pgbackrest.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListarBucket"
        Effect   = "Allow"
        Action   = ["s3:ListBucket", "s3:GetBucketLocation"]
        Resource = "arn:aws:s3:::${var.pgbackrest_bucket}"
      },
      {
        Sid      = "ObjetosDelRepositorio"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = "arn:aws:s3:::${var.pgbackrest_bucket}/*"
      },
    ]
  })
}

resource "aws_iam_instance_profile" "pgbackrest" {
  name = "${var.name}-pgbackrest"
  role = aws_iam_role.pgbackrest.name
}

# Rol del nodo de restauracion PITR: SOLO LECTURA del repositorio. Asi el entorno aislado
# no puede escribir ni borrar respaldos de produccion, aunque se configure mal.
resource "aws_iam_role" "pgrestore" {
  name = "${var.name}-pgrestore"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "pgrestore" {
  name = "lectura-repositorio-pgbackrest"
  role = aws_iam_role.pgrestore.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListarBucket"
        Effect   = "Allow"
        Action   = ["s3:ListBucket", "s3:GetBucketLocation"]
        Resource = "arn:aws:s3:::${var.pgbackrest_bucket}"
      },
      {
        Sid      = "LeerObjetosDelRepositorio"
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = "arn:aws:s3:::${var.pgbackrest_bucket}/*"
      },
    ]
  })
}

resource "aws_iam_instance_profile" "pgrestore" {
  name = "${var.name}-pgrestore"
  role = aws_iam_role.pgrestore.name
}

# ---------------------------------------------------------------------------
# Instancias
# ---------------------------------------------------------------------------
resource "aws_instance" "pg" {
  for_each = var.pg_nodes

  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.pg_instance_type
  subnet_id              = var.data_subnet_ids[each.value.az]
  private_ip             = each.value.ip
  vpc_security_group_ids = [aws_security_group.pg.id]
  iam_instance_profile   = aws_iam_instance_profile.pgbackrest.name

  user_data_base64 = base64gzip(templatefile(var.cloud_init_template, {
    hostname       = each.key
    ssh_public_key = var.ssh_public_key
    files          = [for f in local.files_pg[each.key] : { path = f.path, mode = f.mode, b64 = base64encode(f.content) }]
  }))

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = 20
    encrypted   = true
  }

  tags = { Name = "${var.name}-${each.key}", Role = "postgresql" }

  # Un cambio de AMI o de cloud-init no debe reemplazar un nodo con datos.
  lifecycle {
    ignore_changes = [ami, user_data_base64]
  }
}

resource "aws_instance" "proxy" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.proxy_instance_type
  subnet_id              = var.data_subnet_ids[var.proxy.az]
  private_ip             = var.proxy.ip
  vpc_security_group_ids = [var.data_sg_id]

  user_data_base64 = base64gzip(templatefile(var.cloud_init_template, {
    hostname       = "pgproxy"
    ssh_public_key = var.ssh_public_key
    files          = [for f in local.files_proxy : { path = f.path, mode = f.mode, b64 = base64encode(f.content) }]
  }))

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = 8
    encrypted   = true
  }

  tags = { Name = "${var.name}-pgproxy", Role = "haproxy" }

  lifecycle {
    ignore_changes = [ami]
  }
}

resource "aws_instance" "restore" {
  count = var.enable_restore_node ? 1 : 0

  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.pg_instance_type
  subnet_id              = var.data_subnet_ids[var.restore_node.az]
  private_ip             = var.restore_node.ip
  vpc_security_group_ids = [aws_security_group.restore.id]
  iam_instance_profile   = aws_iam_instance_profile.pgrestore.name

  user_data_base64 = base64gzip(templatefile(var.cloud_init_template, {
    hostname       = "pgrestore"
    ssh_public_key = var.ssh_public_key
    files          = [for f in local.files_restore : { path = f.path, mode = f.mode, b64 = base64encode(f.content) }]
  }))

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = 20
    encrypted   = true
  }

  tags = { Name = "${var.name}-pgrestore", Role = "pitr-aislado" }

  lifecycle {
    ignore_changes = [ami]
  }
}
