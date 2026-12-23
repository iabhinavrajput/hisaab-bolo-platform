# External Secrets copies the database password from Secrets Manager into the cluster. Its pod,
# and no other, gets this role (EKS Pod Identity), and the role can read that one secret.

data "aws_iam_policy_document" "pods_may_use_role" {
  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]
    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "read_database_secret" {
  statement {
    actions   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
    resources = [aws_db_instance.main.master_user_secret[0].secret_arn]
  }
}

resource "aws_iam_role" "external_secrets" {
  name_prefix        = "${var.name}-external-secrets-"
  assume_role_policy = data.aws_iam_policy_document.pods_may_use_role.json
}

resource "aws_iam_role_policy" "external_secrets" {
  name   = "read-database-secret"
  role   = aws_iam_role.external_secrets.id
  policy = data.aws_iam_policy_document.read_database_secret.json
}

resource "aws_eks_pod_identity_association" "external_secrets" {
  cluster_name    = module.eks.cluster_name
  namespace       = "external-secrets"
  service_account = "external-secrets"
  role_arn        = aws_iam_role.external_secrets.arn
}
