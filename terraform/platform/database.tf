resource "aws_security_group" "database" {
  name_prefix = "${var.name}-database-"
  description = "PostgreSQL, reachable from the cluster's nodes only"
  vpc_id      = module.vpc.vpc_id

  # Written here and not as a separate resource, so that this is the complete list: Terraform
  # removes any other way in, also one added by hand. No egress: the database never calls out.
  ingress {
    description     = "PostgreSQL from the nodes"
    security_groups = [module.eks.node_security_group_id]
    protocol        = "tcp"
    from_port       = 5432
    to_port         = 5432
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_db_instance" "main" {
  identifier     = var.name
  engine         = "postgres"
  engine_version = "17" # as in the tests and on kind; AWS picks the newest 17.x
  instance_class = "db.t4g.micro"

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true

  db_name  = "hisaab"
  username = "hisaab"
  # AWS makes the password and keeps it in Secrets Manager. It is never in Git or in the state.
  manage_master_user_password = true

  db_subnet_group_name   = module.vpc.database_subnet_group_name
  vpc_security_group_ids = [aws_security_group.database.id]
  publicly_accessible    = false
  multi_az               = !var.temporary

  backup_retention_period    = var.temporary ? 1 : 14
  copy_tags_to_snapshot      = true
  auto_minor_version_upgrade = true

  deletion_protection       = !var.temporary
  skip_final_snapshot       = var.temporary
  final_snapshot_identifier = var.temporary ? null : "${var.name}-final"
}
