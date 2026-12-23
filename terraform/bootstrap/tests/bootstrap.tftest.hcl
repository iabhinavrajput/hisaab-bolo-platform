mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "111122223333" }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
}

variables {
  alert_email = "someone@example.com"
}

run "state_is_kept_safe" {
  command = plan
  assert {
    condition     = aws_s3_bucket_versioning.state.versioning_configuration[0].status == "Enabled" && aws_s3_bucket_public_access_block.state.restrict_public_buckets && aws_s3_bucket_public_access_block.state.block_public_policy
    error_message = "The state bucket must keep old versions and be closed to the public."
  }
}

run "access_to_the_state_is_recorded" {
  command = plan
  assert {
    condition     = aws_s3_bucket_logging.state.target_prefix == "state/" && aws_s3_bucket_public_access_block.logs.restrict_public_buckets
    error_message = "Reading the state must leave a record, in a private bucket."
  }
}

run "spending_is_reported_early" {
  command = plan
  assert {
    condition     = length(aws_budgets_budget.monthly.notification) == 3 && alltrue([for n in aws_budgets_budget.monthly.notification : contains(n.subscriber_email_addresses, "someone@example.com")])
    error_message = "Three warnings must go to the given address."
  }
}

run "bad_address_is_refused" {
  command = plan
  variables {
    alert_email = "not-an-address"
  }
  expect_failures = [var.alert_email]
}
