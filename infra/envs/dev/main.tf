locals {
  name = "logiandes-dev"

  # Carpeta data/ del repositorio: configuracion del cluster, plantillas, scripts y evidencias (Tarea 3).
  data_dir = "${path.module}/../../../data"
}

module "network" {
  source = "../../modules/network"

  name                = local.name
  vpc_cidr            = "10.0.0.0/16"
  azs                 = var.azs
  public_subnet_cidrs = ["10.0.1.0/24", "10.0.2.0/24"]
  app_subnet_cidrs    = ["10.0.11.0/24", "10.0.12.0/24"]
  data_subnet_cidrs   = ["10.0.21.0/24", "10.0.22.0/24"]
  admin_cidr          = var.admin_cidr
  app_port            = 8080
  region              = var.region
  enable_nat_gateway  = var.enable_nat_gateway
}

module "compute" {
  source = "../../modules/compute"

  name                = local.name
  vpc_id              = module.network.vpc_id
  public_subnet_ids   = module.network.public_subnet_ids
  app_subnet_ids      = module.network.app_subnet_ids
  lb_sg_id            = module.network.lb_sg_id
  bastion_sg_id       = module.network.bastion_sg_id
  app_sg_id           = module.network.app_sg_id
  instance_type       = var.instance_type
  app_instance_type   = var.app_instance_type # Tarea 7: app-1 tambien es el generador de carga k6
  nodes_per_zone      = var.nodes_per_zone
  ssh_public_key      = trimspace(file(pathexpand(var.ssh_public_key_path)))
  cloud_init_template = "${path.module}/cloud-init.yaml"
  app_port            = 8080
  app_docker          = var.enable_messaging # Tarea 5: Docker para los servicios

  health_check = {
    path                = "/healthz"
    interval            = 5
    timeout             = 2
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
}

# ---------------------------------------------------------------------------
# Tarea 3: capa de datos transaccional (Ruta A: Patroni + etcd en tres VM).
# ---------------------------------------------------------------------------
module "database" {
  source = "../../modules/database"

  name             = local.name
  region           = var.region
  vpc_id           = module.network.vpc_id
  data_subnet_ids  = module.network.data_subnet_ids
  app_subnet_cidrs = values(module.network.app_subnet_cidrs)
  app_sg_id        = module.network.app_sg_id
  bastion_sg_id    = module.network.bastion_sg_id
  data_sg_id       = module.network.data_sg_id
  ssh_public_key   = trimspace(file(pathexpand(var.ssh_public_key_path)))

  # Tres nodos en dos zonas: si cae una zona, queda al menos un nodo de base de datos.
  pg_nodes = {
    pg1 = { az = var.azs[0], ip = "10.0.21.11" }
    pg2 = { az = var.azs[1], ip = "10.0.22.12" }
    pg3 = { az = var.azs[0], ip = "10.0.21.13" }
  }
  proxy               = { az = var.azs[0], ip = "10.0.21.10" }
  restore_node        = { az = var.azs[1], ip = "10.0.22.20" }
  enable_restore_node = var.enable_restore_node

  pgbackrest_bucket    = var.pgbackrest_bucket
  pgbackrest_repo_path = var.pgbackrest_repo_path
  config_dir           = local.data_dir
  cloud_init_template  = "${path.module}/cloud-init-datos.yaml"

  tls = {
    ca_cert     = file("${local.data_dir}/tls/ca.crt")
    server_cert = file("${local.data_dir}/tls/server.crt")
    server_key  = file("${local.data_dir}/tls/server.key")
  }

  secrets = {
    postgres_password    = var.pg_postgres_password
    replication_password = var.pg_replication_password
    restapi_password     = var.pg_restapi_password
    pgbackrest_cipher    = var.pgbackrest_cipher_pass
  }

  # Las instancias se crean despues del NAT Gateway y su ruta, para que puedan instalar paquetes.
  depends_on = [module.network]
}

# ---------------------------------------------------------------------------
# Tarea 4: almacenamiento de objetos. Cuatro nodos Silo (fork comunitario de MinIO) con una
# unidad EBS cada uno, HAProxy, KES y OpenBao, en Docker Compose (carpeta storage/).
# La VM queda en la subred de datos de us-east-1b; la API S3 (9000/TCP) solo acepta a la
# capa de datos, al nodo de restauracion y a la subred de aplicacion (documentos, Tarea 5).
# ---------------------------------------------------------------------------
module "storage" {
  source = "../../modules/storage"
  count  = var.enable_storage ? 1 : 0

  name                = local.name
  vpc_id              = module.network.vpc_id
  subnet_id           = module.network.data_subnet_ids[var.azs[1]]
  private_ip          = "10.0.22.30"
  instance_type       = var.storage_instance_type
  ssh_public_key      = trimspace(file(pathexpand(var.ssh_public_key_path)))
  bastion_sg_id       = module.network.bastion_sg_id
  cloud_init_template = "${path.module}/cloud-init-almacenamiento.yaml"

  client_sg_ids = {
    postgresql   = module.database.pg_security_group_id
    restauracion = module.database.restore_security_group_id
    aplicacion   = module.network.app_sg_id
  }

  depends_on = [module.network]
}

# ---------------------------------------------------------------------------
# Tarea 5: integracion asincrona. Cluster RabbitMQ 4.x de tres nodos con colas de quorum, en
# las subredes de datos (mq1 y mq3 en la zona A, mq2 en la zona B). Si cae la zona B quedan
# dos nodos (mayoria); si cae la zona A el cluster pierde el quorum (limitacion documentada en
# el informe: en produccion, tres zonas). Los servicios corren en app-1 y app-2 con Docker.
# ---------------------------------------------------------------------------
module "messaging" {
  source = "../../modules/messaging"
  count  = var.enable_messaging ? 1 : 0

  name           = local.name
  vpc_id         = module.network.vpc_id
  instance_type  = var.mq_instance_type
  ssh_public_key = trimspace(file(pathexpand(var.ssh_public_key_path)))
  bastion_sg_id  = module.network.bastion_sg_id

  nodes = {
    mq1 = { az = var.azs[0], ip = "10.0.21.40", subnet_id = module.network.data_subnet_ids[var.azs[0]] }
    mq2 = { az = var.azs[1], ip = "10.0.22.40", subnet_id = module.network.data_subnet_ids[var.azs[1]] }
    mq3 = { az = var.azs[0], ip = "10.0.21.41", subnet_id = module.network.data_subnet_ids[var.azs[0]] }
  }

  client_sg_ids = {
    aplicacion = module.network.app_sg_id
  }

  cloud_init_template = "${path.module}/cloud-init-mensajeria.yaml"

  depends_on = [module.network]
}

# ---------------------------------------------------------------------------
# Tarea 6: borde seguro y Zero Trust (Tarea 7: + nodo worker k8s2 y acceso a la API de RabbitMQ). Un nodo k3s en la subred de aplicacion de la zona A
# (m7i-flex.large, 8 GiB) con Istio (mTLS estricto), Keycloak (OIDC) y el borde Nginx con
# ModSecurity y OWASP CRS. Los servicios de la Tarea 5 pasan de Docker Compose a pods; siguen
# usando el PostgreSQL de la Tarea 3 y el RabbitMQ de la Tarea 5. El borde se usa por tunel SSH.
# ---------------------------------------------------------------------------
module "kubernetes" {
  source = "../../modules/kubernetes"
  count  = var.enable_kubernetes ? 1 : 0

  name                = local.name
  vpc_id              = module.network.vpc_id
  az                  = var.azs[0]
  subnet_id           = module.network.app_subnet_ids[var.azs[0]]
  private_ip          = "10.0.11.50"
  instance_type       = var.k8s_instance_type
  k3s_version         = var.k3s_version
  ssh_public_key      = trimspace(file(pathexpand(var.ssh_public_key_path)))
  app_sg_id           = module.network.app_sg_id
  bastion_sg_id       = module.network.bastion_sg_id
  cloud_init_template = "${path.module}/cloud-init-kubernetes.yaml"

  # Tarea 7: segundo nodo (worker) en la zona B, para que el escalado tenga donde crear replicas y
  # para repartir las replicas entre dos zonas. RabbitMQ: KEDA (15671) y Prometheus (15692).
  # Proyecto Final: tercer nodo (k8s3) en la zona B, para el experimento de caida de un nodo y para la
  # observabilidad (Loki, Tempo y el colector de trazas corren en k8s3).
  workers = merge(
    var.enable_k8s_worker ? {
      k8s2 = { az = var.azs[1], subnet_id = module.network.app_subnet_ids[var.azs[1]], private_ip = "10.0.12.50" }
    } : {},
    var.enable_k8s3 ? {
      k8s3 = { az = var.azs[1], subnet_id = module.network.app_subnet_ids[var.azs[1]], private_ip = "10.0.12.51" }
    } : {}
  )

  # Proyecto Final (ADR-0016): NLB interno del borde con una IP fija por zona.
  borde_nlb = var.enable_borde_nlb
  borde_nlb_mapeo = {
    a = { subnet_id = module.network.app_subnet_ids[var.azs[0]], ip = "10.0.11.250" }
    b = { subnet_id = module.network.app_subnet_ids[var.azs[1]], ip = "10.0.12.250" }
  }
  # Bastion (subredes publicas) y app-1 (subredes de aplicacion): el NLB conserva su IP de origen.
  borde_nlb_clientes = ["10.0.1.0/24", "10.0.2.0/24", "10.0.11.0/24", "10.0.12.0/24"]
  agent_cloud_init_template = "${path.module}/cloud-init-kubernetes-agente.yaml"
  acceso_rabbitmq           = var.enable_messaging
  mq_sg_id                  = try(module.messaging[0].security_group_id, null)

  depends_on = [module.network]
}
