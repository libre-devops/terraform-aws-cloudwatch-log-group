# A key and the log groups that it encrypts, made in one apply by tests/new_key_caller. The aws provider is
# mocked, so the apply makes nothing and calls nothing.

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111122223333"
    }
  }

  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }

  mock_data "aws_region" {
    defaults = {
      region = "eu-west-2"
    }
  }

  mock_resource "aws_cloudwatch_log_group" {
    defaults = {
      arn = "arn:aws:logs:eu-west-2:111122223333:log-group:/ldo/tst/generated-20270102"
    }
  }

  mock_resource "aws_kms_key" {
    defaults = {
      arn = "arn:aws:kms:eu-west-2:111122223333:key/1234abcd-12ab-34cd-56ef-1234567890ab"
    }
  }
}

# An apply, because the key's ARN is not known at plan. It fails at its own plan if the key's policy waits
# for the log group, or if the caller cannot tell by then that it was given the IAM policies.
run "key_and_log_group_in_one_apply" {
  command = apply

  module {
    source = "./tests/new_key_caller"
  }

  assert {
    condition     = output.log_group_keys == { "/ldo/tst/app" = "arn:aws:kms:eu-west-2:111122223333:key/1234abcd-12ab-34cd-56ef-1234567890ab", "generated" = "arn:aws:kms:eu-west-2:111122223333:key/1234abcd-12ab-34cd-56ef-1234567890ab" }
    error_message = "Both log groups should be encrypted with the key of kms_key_ids."
  }

  assert {
    condition = [for s in output.key_policy.Statement : s.Condition if startswith(s.Sid, "CloudWatchLogsUseKey")] == [
      { StringEquals = { "kms:EncryptionContext:aws:logs:arn" = ["arn:aws:logs:eu-west-2:111122223333:log-group:/ldo/tst/app"] } },
      { StringLike = { "kms:EncryptionContext:aws:logs:arn" = ["arn:aws:logs:eu-west-2:111122223333:log-group:/ldo/tst/generated-*"] } },
    ]
    error_message = "The key's policy should let CloudWatch Logs in for these log groups only."
  }

  assert {
    condition     = keys(output.attached) == ["read", "read-one", "write", "write-one"]
    error_message = "Every policy should be attached."
  }

  assert {
    condition     = alltrue([for policy in values(output.attached) : reverse(policy.Statement)[0].Resource == ["arn:aws:kms:eu-west-2:111122223333:key/1234abcd-12ab-34cd-56ef-1234567890ab"]])
    error_message = "The policies should name the key once its ARN is known, and name it once."
  }

  assert {
    condition     = output.attached["write"].Statement[0].Resource == ["arn:aws:logs:eu-west-2:111122223333:log-group:/ldo/tst/app:*", "arn:aws:logs:eu-west-2:111122223333:log-group:/ldo/tst/generated-20270102:*"]
    error_message = "A policy should name a log group by its name, and one with name_prefix by the name that AWS made up."
  }
}
