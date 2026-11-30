locals {
  name = "logiandes-dev"
}

module "network" {
  source = "../../modules/network"

  name                = local.name
  vpc_cidr            = "10.0.0.0/16"
  azs                 = var.azs
  public_subnet_cidrs = ["10.0.1.0/24", "10.0.2.0/24"]
  app_subnet_cidrs    = ["10.0.11.0/24", "10.0.12.0/24"]
  data_subnet_cidrs   = ["10.0.21.0/24"]
  admin_cidr          = var.admin_cidr
  app_port            = 8080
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
  nodes_per_zone      = var.nodes_per_zone
  ssh_public_key      = trimspace(file(pathexpand(var.ssh_public_key_path)))
  cloud_init_template = "${path.module}/cloud-init.yaml"
  app_port            = 8080

  health_check = {
    path                = "/healthz"
    interval            = 5
    timeout             = 2
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
}
