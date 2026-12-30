policytest {
  targets = ["cloudwatch_log_group.policy.hcl"]
}

# What the module builds when only the required inputs are given.
resource "aws_cloudwatch_log_group" "module_defaults" {
  attrs = {
    retention_in_days = 90
  }
}

# The shortest retention there is.
resource "aws_cloudwatch_log_group" "one_day" {
  attrs = {
    retention_in_days = 1
  }
}

resource "aws_cloudwatch_log_group" "never_expires" {
  expect_failure = true
  attrs = {
    retention_in_days = 0
  }
}

# Log events never expire when nobody asks for a retention.
resource "aws_cloudwatch_log_group" "left_out" {
  expect_failure = true
  attrs = {
    retention_in_days = null
  }
}
