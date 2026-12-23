module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.31.0"

  name               = var.name
  kubernetes_version = var.kubernetes_version

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  # Nodes use the private address; people come from the addresses named in admin_cidrs.
  endpoint_private_access      = true
  endpoint_public_access       = true
  endpoint_public_access_cidrs = var.admin_cidrs

  # Whoever creates the cluster may administer it. Everyone else needs an access entry.
  enable_cluster_creator_admin_permissions = true

  deletion_protection                    = !var.temporary
  cloudwatch_log_group_retention_in_days = 7

  addons = {
    vpc-cni                = { before_compute = true, most_recent = true }
    eks-pod-identity-agent = { before_compute = true, most_recent = true }
    kube-proxy             = { most_recent = true }
    coredns                = { most_recent = true }
    metrics-server         = { most_recent = true } # autoscaling reads it
  }

  eks_managed_node_groups = {
    main = {
      ami_type       = "AL2023_ARM_64_STANDARD"
      instance_types = [var.node_type]
      min_size       = var.node_count
      desired_size   = var.node_count
      max_size       = var.node_count + 1 # room for one more while nodes are replaced
    }
  }
}
