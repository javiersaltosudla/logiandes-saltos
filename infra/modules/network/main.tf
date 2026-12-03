locals {
  public_subnets = { for i, az in var.azs : az => var.public_subnet_cidrs[i] }
  app_subnets    = { for i, az in var.azs : az => var.app_subnet_cidrs[i] }
  data_subnets   = { for i, cidr in var.data_subnet_cidrs : var.azs[i] => cidr }
}

# ---------------------------------------------------------------------------
# Red
# ---------------------------------------------------------------------------
resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "${var.name}-vpc" }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = { Name = "${var.name}-igw" }
}

resource "aws_subnet" "public" {
  for_each = local.public_subnets

  vpc_id                  = aws_vpc.this.id
  availability_zone       = each.key
  cidr_block              = each.value
  map_public_ip_on_launch = false

  tags = { Name = "${var.name}-public-${each.key}", Tier = "public" }
}

resource "aws_subnet" "app" {
  for_each = local.app_subnets

  vpc_id                  = aws_vpc.this.id
  availability_zone       = each.key
  cidr_block              = each.value
  map_public_ip_on_launch = false

  tags = { Name = "${var.name}-app-${each.key}", Tier = "app" }
}

resource "aws_subnet" "data" {
  for_each = local.data_subnets

  vpc_id                  = aws_vpc.this.id
  availability_zone       = each.key
  cidr_block              = each.value
  map_public_ip_on_launch = false

  tags = { Name = "${var.name}-data-${each.key}", Tier = "data" }
}

# Las subredes publicas salen a Internet por el Internet Gateway.
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = { Name = "${var.name}-rt-public" }
}

resource "aws_route_table_association" "public" {
  for_each = aws_subnet.public

  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

# Las subredes de aplicacion y de datos solo tienen la ruta local de la VPC.
# Desde la Tarea 3 se puede activar un NAT Gateway (enable_nat_gateway) para instalar
# paquetes, y siempre existe un endpoint de S3 para los respaldos de pgBackRest.
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.this.id

  tags = { Name = "${var.name}-rt-private" }
}

# Endpoint de tipo Gateway para S3: el trafico hacia S3 no sale a Internet ni pasa por el NAT.
# No tiene costo por hora ni por GB.
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${var.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.private.id]

  tags = { Name = "${var.name}-s3-endpoint" }
}

# NAT Gateway opcional (Tarea 3): salida a Internet de las subredes privadas solo para
# instalar paquetes. Cuesta por hora; desactivelo cuando no lo necesite.
resource "aws_eip" "nat" {
  count = var.enable_nat_gateway ? 1 : 0

  domain = "vpc"

  tags = { Name = "${var.name}-nat-eip" }
}

resource "aws_nat_gateway" "this" {
  count = var.enable_nat_gateway ? 1 : 0

  allocation_id = aws_eip.nat[0].id
  subnet_id     = aws_subnet.public[var.azs[0]].id

  tags = { Name = "${var.name}-nat" }

  depends_on = [aws_internet_gateway.this]
}

resource "aws_route" "private_nat" {
  count = var.enable_nat_gateway ? 1 : 0

  route_table_id         = aws_route_table.private.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.this[0].id
}

resource "aws_route_table_association" "app" {
  for_each = aws_subnet.app

  subnet_id      = each.value.id
  route_table_id = aws_route_table.private.id
}

resource "aws_route_table_association" "data" {
  for_each = aws_subnet.data

  subnet_id      = each.value.id
  route_table_id = aws_route_table.private.id
}

# El security group por defecto queda sin reglas: elimina el trafico implicito.
resource "aws_default_security_group" "default" {
  vpc_id = aws_vpc.this.id

  tags = { Name = "${var.name}-default-sg-sin-reglas" }
}

# ---------------------------------------------------------------------------
# Firewall (security groups). Todo lo que no figura aqui queda denegado.
# ---------------------------------------------------------------------------
resource "aws_security_group" "lb" {
  name        = "${var.name}-lb-sg"
  description = "Balanceador - HTTP desde Internet"
  vpc_id      = aws_vpc.this.id

  tags = { Name = "${var.name}-lb-sg" }
}

resource "aws_security_group" "bastion" {
  name        = "${var.name}-bastion-sg"
  description = "Bastion - SSH solo desde la IP del administrador"
  vpc_id      = aws_vpc.this.id

  tags = { Name = "${var.name}-bastion-sg" }
}

resource "aws_security_group" "app" {
  name        = "${var.name}-app-sg"
  description = "Nodos de aplicacion - trafico desde el balanceador y SSH desde el bastion"
  vpc_id      = aws_vpc.this.id

  tags = { Name = "${var.name}-app-sg" }
}

resource "aws_security_group" "data" {
  name        = "${var.name}-data-sg"
  description = "Subred de datos - PostgreSQL desde la capa de aplicacion (Tarea 3)"
  vpc_id      = aws_vpc.this.id

  tags = { Name = "${var.name}-data-sg" }
}

# Flujo 1: Internet -> balanceador (80/TCP)
resource "aws_vpc_security_group_ingress_rule" "lb_http" {
  security_group_id = aws_security_group.lb.id
  description       = "HTTP desde Internet"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

# Flujo 3: balanceador -> nodos (puerto de aplicacion y health checks)
resource "aws_vpc_security_group_egress_rule" "lb_to_app" {
  security_group_id            = aws_security_group.lb.id
  description                  = "Hacia los nodos de aplicacion"
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = var.app_port
  to_port                      = var.app_port
}

resource "aws_vpc_security_group_ingress_rule" "app_from_lb" {
  security_group_id            = aws_security_group.app.id
  description                  = "Trafico y health checks desde el balanceador"
  referenced_security_group_id = aws_security_group.lb.id
  ip_protocol                  = "tcp"
  from_port                    = var.app_port
  to_port                      = var.app_port
}

# Flujo 2: IP del administrador -> bastion (22/TCP)
resource "aws_vpc_security_group_ingress_rule" "bastion_ssh" {
  security_group_id = aws_security_group.bastion.id
  description       = "SSH desde la IP del administrador"
  cidr_ipv4         = var.admin_cidr
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
}

# Flujo 4: bastion -> nodos (22/TCP, ProxyJump)
resource "aws_vpc_security_group_egress_rule" "bastion_to_app" {
  security_group_id            = aws_security_group.bastion.id
  description                  = "SSH hacia los nodos de aplicacion"
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

resource "aws_vpc_security_group_ingress_rule" "app_from_bastion" {
  security_group_id            = aws_security_group.app.id
  description                  = "SSH desde el bastion"
  referenced_security_group_id = aws_security_group.bastion.id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

# Flujo 5: subredes de aplicacion -> subred de datos (5432/TCP). En la Tarea 3 el destino
# es el HAProxy de la capa de datos (punto de acceso de lectura-escritura).
resource "aws_vpc_security_group_egress_rule" "app_to_data" {
  for_each = local.data_subnets

  security_group_id = aws_security_group.app.id
  description       = "PostgreSQL hacia la subred de datos ${each.key}"
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = var.db_port
  to_port           = var.db_port
}

resource "aws_vpc_security_group_ingress_rule" "data_from_app" {
  for_each = local.app_subnets

  security_group_id = aws_security_group.data.id
  description       = "PostgreSQL desde la subred de aplicacion ${each.key}"
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = var.db_port
  to_port           = var.db_port
}
