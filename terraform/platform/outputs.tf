output "connect" {
  description = "Run this to use kubectl with the cluster."
  value       = "aws eks update-kubeconfig --region ${var.region} --name ${module.eks.cluster_name}"
}

output "database_address" {
  description = "Host name of the database, reachable only from the cluster."
  value       = aws_db_instance.main.address
}

output "database_secret_arn" {
  description = "Where the database password is kept in Secrets Manager."
  value       = aws_db_instance.main.master_user_secret[0].secret_arn
}
