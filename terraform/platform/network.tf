locals {
  zones = ["${var.region}a", "${var.region}b"] # EKS needs two
}

# Three layers: public (only the way out and load balancers), private (nodes) and database
# (no way to or from the internet).
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "6.9.0"

  name = var.name
  cidr = "10.20.0.0/16"
  azs  = local.zones

  public_subnets   = ["10.20.0.0/24", "10.20.1.0/24"]
  private_subnets  = ["10.20.16.0/20", "10.20.32.0/20"] # large: every pod gets an address here
  database_subnets = ["10.20.64.0/24", "10.20.65.0/24"]

  create_database_subnet_group       = true
  create_database_subnet_route_table = true

  enable_nat_gateway = true
  # One for both zones, about half the price. If its zone fails, the other zone's nodes cannot
  # reach the internet. For real production: one per zone.
  single_nat_gateway = var.temporary

  # How Kubernetes finds where to put load balancers.
  public_subnet_tags  = { "kubernetes.io/role/elb" = "1" }
  private_subnet_tags = { "kubernetes.io/role/internal-elb" = "1" }
}
