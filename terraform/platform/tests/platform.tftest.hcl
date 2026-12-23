# terraform test, against a pretend AWS: no account, no cost. It checks what we decided, not
# whether AWS accepts it.
mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws", dns_suffix = "amazonaws.com" }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "111122223333", arn = "arn:aws:iam::111122223333:user/test" }
  }
  mock_data "aws_iam_session_context" {
    defaults = { issuer_arn = "arn:aws:iam::111122223333:user/test" }
  }
  mock_data "aws_eks_addon_version" {
    defaults = { version = "v1.0.0-eksbuild.1" }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::111122223333:role/test" }
  }
  mock_resource "aws_iam_policy" {
    defaults = { arn = "arn:aws:iam::111122223333:policy/test" }
  }
  mock_resource "aws_kms_key" {
    defaults = { arn = "arn:aws:kms:ap-south-1:111122223333:key/test" }
  }
  mock_resource "aws_launch_template" {
    defaults = { id = "lt-0123456789abcdef0", latest_version = 1 }
  }
  mock_resource "aws_eks_cluster" {
    defaults = {
      arn                   = "arn:aws:eks:ap-south-1:111122223333:cluster/hisaab"
      certificate_authority = [{ data = "dGVzdA==" }]
      identity              = [{ oidc = [{ issuer = "https://oidc.eks.ap-south-1.amazonaws.com/id/TEST" }] }]
    }
  }
  mock_resource "aws_db_instance" {
    defaults = { master_user_secret = [{ secret_arn = "arn:aws:secretsmanager:ap-south-1:111122223333:secret:test" }] }
  }
}
mock_provider "tls" {
  mock_data "tls_certificate" {
    defaults = { certificates = [{ sha1_fingerprint = "0000000000000000000000000000000000000000" }] }
  }
}
mock_provider "time" {}

variables {
  admin_cidrs = ["203.0.113.7/32"]
}

run "database_is_private" {
  assert {
    condition     = !aws_db_instance.main.publicly_accessible && aws_db_instance.main.storage_encrypted
    error_message = "The database must be encrypted and unreachable from the internet."
  }
  assert {
    condition = (
      length(aws_db_instance.main.vpc_security_group_ids) == 1 &&
      contains(aws_db_instance.main.vpc_security_group_ids, aws_security_group.database.id) &&
      length(aws_security_group.database.ingress) == 1 &&
      alltrue([for way in aws_security_group.database.ingress :
        length(way.security_groups) == 1 && contains(way.security_groups, module.eks.node_security_group_id) &&
        length(coalesce(way.cidr_blocks, [])) == 0 && length(coalesce(way.ipv6_cidr_blocks, [])) == 0 &&
      way.from_port == 5432 && way.to_port == 5432])
    )
    error_message = "Only the nodes may reach the database."
  }
  assert {
    condition     = aws_db_instance.main.manage_master_user_password && aws_db_instance.main.password == null
    error_message = "AWS keeps the password; it must not be written here."
  }
}

run "temporary_can_be_deleted" {
  assert {
    condition     = !aws_db_instance.main.deletion_protection && aws_db_instance.main.skip_final_snapshot && length(module.vpc.natgw_ids) == 1
    error_message = "A one-day environment must be cheap and easy to delete."
  }
}

run "lasting_is_protected" {
  variables {
    temporary = false
  }
  assert {
    condition     = aws_db_instance.main.deletion_protection && !aws_db_instance.main.skip_final_snapshot && aws_db_instance.main.multi_az && aws_db_instance.main.backup_retention_period == 14
    error_message = "A lasting environment needs protection, a standby and two weeks of backups."
  }
  assert {
    condition     = length(module.vpc.natgw_ids) == 2
    error_message = "A lasting environment needs a way out in each zone."
  }
}

run "whole_internet_is_refused" {
  command = plan
  variables {
    admin_cidrs = ["0.0.0.0/0"]
  }
  expect_failures = [var.admin_cidrs]
}

run "large_network_is_refused" {
  command = plan
  variables {
    admin_cidrs = ["203.0.113.7/32", "10.0.0.0/8"]
  }
  expect_failures = [var.admin_cidrs]
}

run "one_node_is_refused" {
  command = plan
  variables {
    node_count = 1
  }
  expect_failures = [var.node_count]
}
