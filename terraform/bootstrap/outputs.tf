output "state_bucket" {
  description = "Give this to the platform: terraform init -backend-config=bucket=<this>"
  value       = aws_s3_bucket.state.id
}
