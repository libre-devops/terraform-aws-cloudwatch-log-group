# Plan-time tests for the module. The aws provider is mocked, so no credentials and no cloud calls
# are needed:
#   terraform init -backend=false && terraform test

mock_provider "aws" {
  mock_resource "aws_cloudwatch_log_group" {
    defaults = {
      arn = "arn:aws:logs:eu-west-2:111122223333:log-group:/ldo/tst/app"
    }
    override_during = plan
  }

  mock_resource "aws_cloudwatch_log_stream" {
    defaults = {
      arn = "arn:aws:logs:eu-west-2:111122223333:log-group:/ldo/tst/app:log-stream:web"
    }
    override_during = plan
  }

  mock_resource "aws_cloudwatch_log_metric_filter" {
    defaults = {
      id = "errors"
    }
    override_during = plan
  }

  mock_resource "aws_cloudwatch_log_subscription_filter" {
    defaults = {
      id = "cwlsf-1234567890"
    }
    override_during = plan
  }
}

# Makes its values up at apply, for the one run that applies. It touches no cloud either.
mock_provider "aws" {
  alias = "applies"
}

variables {
  log_groups = {
    "/ldo/tst/app" = {}
  }
}

# What the module builds from the required inputs only.
run "defaults" {
  command = plan

  assert {
    condition     = aws_cloudwatch_log_group.this["/ldo/tst/app"].name == "/ldo/tst/app"
    error_message = "The log group's name should be the map key."
  }

  assert {
    condition     = aws_cloudwatch_log_group.this["/ldo/tst/app"].retention_in_days == 90
    error_message = "Log events should expire after 90 days."
  }

  assert {
    condition     = aws_cloudwatch_log_group.this["/ldo/tst/app"].log_group_class == "STANDARD"
    error_message = "The log group should be of the STANDARD class."
  }

  assert {
    condition     = aws_cloudwatch_log_group.this["/ldo/tst/app"].deletion_protection_enabled == false && aws_cloudwatch_log_group.this["/ldo/tst/app"].skip_destroy == false
    error_message = "Terraform should be able to delete the log group it made."
  }

  assert {
    condition     = aws_cloudwatch_log_group.this["/ldo/tst/app"].kms_key_id == null
    error_message = "With no key given, none should be sent."
  }

  assert {
    condition = alltrue([
      length(aws_cloudwatch_log_metric_filter.this) == 0,
      length(aws_cloudwatch_log_subscription_filter.this) == 0,
      length(aws_cloudwatch_log_data_protection_policy.this) == 0,
      length(aws_cloudwatch_log_stream.this) == 0,
    ])
    error_message = "A log group should get no filters, policy or streams unless they are asked for."
  }
}

run "settings_pass_through" {
  command = plan

  variables {
    region = "eu-west-1"
    log_groups = {
      "/ldo/tst/app" = {
        retention_in_days           = 365
        kms_key_id                  = "arn:aws:kms:eu-west-1:111122223333:key/1234abcd-12ab-34cd-56ef-1234567890ab"
        deletion_protection_enabled = true
        skip_destroy                = true
        streams                     = ["web"]
        data_protection_policy      = "{\"Name\":\"mask\",\"Version\":\"2021-06-01\",\"Statement\":[{\"DataIdentifier\":[\"arn:aws:dataprotection::aws:data-identifier/EmailAddress\"],\"Operation\":{\"Audit\":{\"FindingsDestination\":{}}}},{\"DataIdentifier\":[\"arn:aws:dataprotection::aws:data-identifier/EmailAddress\"],\"Operation\":{\"Deidentify\":{\"MaskConfig\":{}}}}]}"

        metric_filters = {
          errors = { pattern = "ERROR", metric_transformation = { name = "Errors", namespace = "ldo/tst" } }
        }

        subscription_filters = {
          all = { destination_arn = "arn:aws:lambda:eu-west-1:111122223333:function:forward" }
        }
      }
    }
  }

  assert {
    condition     = aws_cloudwatch_log_group.this["/ldo/tst/app"].retention_in_days == 365 && aws_cloudwatch_log_group.this["/ldo/tst/app"].kms_key_id == "arn:aws:kms:eu-west-1:111122223333:key/1234abcd-12ab-34cd-56ef-1234567890ab"
    error_message = "retention_in_days and kms_key_id should pass through."
  }

  assert {
    condition     = aws_cloudwatch_log_group.this["/ldo/tst/app"].deletion_protection_enabled == true && aws_cloudwatch_log_group.this["/ldo/tst/app"].skip_destroy == true
    error_message = "deletion_protection_enabled and skip_destroy should pass through."
  }

  assert {
    condition = alltrue([
      aws_cloudwatch_log_group.this["/ldo/tst/app"].region == "eu-west-1",
      aws_cloudwatch_log_metric_filter.this["/ldo/tst/app:errors"].region == "eu-west-1",
      aws_cloudwatch_log_subscription_filter.this["/ldo/tst/app:all"].region == "eu-west-1",
      aws_cloudwatch_log_data_protection_policy.this["/ldo/tst/app"].region == "eu-west-1",
      aws_cloudwatch_log_stream.this["/ldo/tst/app:web"].region == "eu-west-1",
    ])
    error_message = "region should reach the log group and everything in it."
  }
}

run "tags_are_merged" {
  command = plan

  variables {
    tags = { Environment = "tst", Owner = "platform" }
    log_groups = {
      "/ldo/tst/app" = { tags = { Data = "Logs", Owner = "security" } }
    }
  }

  assert {
    condition     = aws_cloudwatch_log_group.this["/ldo/tst/app"].tags == tomap({ Environment = "tst", Owner = "security", Data = "Logs" })
    error_message = "A log group's own tags should be merged over the module's tags."
  }
}

run "a_name_prefix_replaces_the_name" {
  command = plan

  variables {
    log_groups = {
      "app"  = { name_prefix = "/ldo/tst/app-", streams = ["web"] }
      "/two" = {}
    }
  }

  assert {
    condition     = aws_cloudwatch_log_group.this["app"].name_prefix == "/ldo/tst/app-" && aws_cloudwatch_log_group.this["app"].name != "app"
    error_message = "With name_prefix set, the prefix should be sent and the map key should not be the name."
  }

  assert {
    condition     = aws_cloudwatch_log_group.this["/two"].name == "/two"
    error_message = "Without name_prefix, the map key should be the name."
  }

  assert {
    condition     = aws_cloudwatch_log_stream.this["app:web"].log_group_name == aws_cloudwatch_log_group.this["app"].name
    error_message = "What is in the log group should follow the generated name."
  }
}

run "metric_filters" {
  command = plan

  variables {
    log_groups = {
      "/ldo/tst/app" = {
        metric_filters = {
          errors = {
            pattern               = "ERROR"
            metric_transformation = { name = "Errors", namespace = "ldo/tst" }
          }
          bytes = {
            pattern                   = "[ip, user, time, request, status, size]"
            apply_on_transformed_logs = true
            metric_transformation     = { name = "Bytes", namespace = "ldo/tst", value = "$size", unit = "Bytes", dimensions = { Status = "$status" } }
          }
          every_event = {
            pattern               = ""
            metric_transformation = { name = "Events", namespace = "ldo/tst", unit = "Count", default_value = 0 }
          }
        }
      }
    }
  }

  assert {
    condition     = toset(keys(aws_cloudwatch_log_metric_filter.this)) == toset(["/ldo/tst/app:errors", "/ldo/tst/app:bytes", "/ldo/tst/app:every_event"])
    error_message = "Each metric filter should be keyed by its log group and its own name."
  }

  assert {
    condition     = aws_cloudwatch_log_metric_filter.this["/ldo/tst/app:errors"].name == "errors" && aws_cloudwatch_log_metric_filter.this["/ldo/tst/app:errors"].log_group_name == "/ldo/tst/app" && aws_cloudwatch_log_metric_filter.this["/ldo/tst/app:errors"].pattern == "ERROR"
    error_message = "A metric filter should carry its own name, its log group's name and its pattern."
  }

  assert {
    condition     = aws_cloudwatch_log_metric_filter.this["/ldo/tst/app:errors"].metric_transformation[0].value == "1" && aws_cloudwatch_log_metric_filter.this["/ldo/tst/app:errors"].metric_transformation[0].unit == "None" && aws_cloudwatch_log_metric_filter.this["/ldo/tst/app:errors"].metric_transformation[0].default_value == null
    error_message = "A metric filter should count the matching events unless told otherwise, with no default value."
  }

  assert {
    condition = alltrue([
      aws_cloudwatch_log_metric_filter.this["/ldo/tst/app:bytes"].metric_transformation[0].name == "Bytes",
      aws_cloudwatch_log_metric_filter.this["/ldo/tst/app:bytes"].metric_transformation[0].namespace == "ldo/tst",
      aws_cloudwatch_log_metric_filter.this["/ldo/tst/app:bytes"].metric_transformation[0].value == "$size",
      aws_cloudwatch_log_metric_filter.this["/ldo/tst/app:bytes"].metric_transformation[0].unit == "Bytes",
      aws_cloudwatch_log_metric_filter.this["/ldo/tst/app:bytes"].metric_transformation[0].dimensions == tomap({ Status = "$status" }),
      aws_cloudwatch_log_metric_filter.this["/ldo/tst/app:bytes"].apply_on_transformed_logs == true,
    ])
    error_message = "Every setting of a metric filter should pass through."
  }

  assert {
    condition     = aws_cloudwatch_log_metric_filter.this["/ldo/tst/app:every_event"].pattern == "" && aws_cloudwatch_log_metric_filter.this["/ldo/tst/app:every_event"].metric_transformation[0].default_value == "0"
    error_message = "An empty pattern and a default_value of 0 should be sent, not dropped."
  }
}

run "subscription_filters" {
  command = plan

  variables {
    log_groups = {
      "/ldo/tst/app" = {
        subscription_filters = {
          to_function = { destination_arn = "arn:aws:lambda:eu-west-2:111122223333:function:forward" }
          to_stream = {
            destination_arn           = "arn:aws:kinesis:eu-west-2:111122223333:stream/logs"
            role_arn                  = "arn:aws:iam::111122223333:role/logs-to-kinesis"
            filter_pattern            = "ERROR"
            distribution              = "Random"
            emit_system_fields        = ["@aws.account", "@aws.region"]
            apply_on_transformed_logs = true
          }
        }
      }
    }
  }

  assert {
    condition     = aws_cloudwatch_log_subscription_filter.this["/ldo/tst/app:to_function"].name == "to_function" && aws_cloudwatch_log_subscription_filter.this["/ldo/tst/app:to_function"].log_group_name == "/ldo/tst/app" && aws_cloudwatch_log_subscription_filter.this["/ldo/tst/app:to_function"].destination_arn == "arn:aws:lambda:eu-west-2:111122223333:function:forward"
    error_message = "A subscription filter should carry its own name, its log group's name and its destination."
  }

  assert {
    condition     = aws_cloudwatch_log_subscription_filter.this["/ldo/tst/app:to_function"].filter_pattern == "" && aws_cloudwatch_log_subscription_filter.this["/ldo/tst/app:to_function"].distribution == "ByLogStream" && length(aws_cloudwatch_log_subscription_filter.this["/ldo/tst/app:to_function"].emit_system_fields) == 0
    error_message = "A subscription filter should send every event, by stream and with no extra fields, unless told otherwise."
  }

  assert {
    condition = alltrue([
      aws_cloudwatch_log_subscription_filter.this["/ldo/tst/app:to_stream"].role_arn == "arn:aws:iam::111122223333:role/logs-to-kinesis",
      aws_cloudwatch_log_subscription_filter.this["/ldo/tst/app:to_stream"].filter_pattern == "ERROR",
      aws_cloudwatch_log_subscription_filter.this["/ldo/tst/app:to_stream"].distribution == "Random",
      aws_cloudwatch_log_subscription_filter.this["/ldo/tst/app:to_stream"].emit_system_fields == toset(["@aws.account", "@aws.region"]),
      aws_cloudwatch_log_subscription_filter.this["/ldo/tst/app:to_stream"].apply_on_transformed_logs == true,
    ])
    error_message = "Every setting of a subscription filter should pass through."
  }
}

# With "/" between the two, both streams would be keyed /ldo/tst/app/web.
run "nested_keys_do_not_collide" {
  command = plan

  variables {
    log_groups = {
      "/ldo/tst"     = { streams = ["app/web"] }
      "/ldo/tst/app" = { streams = ["web"] }
    }
  }

  assert {
    condition     = toset(keys(aws_cloudwatch_log_stream.this)) == toset(["/ldo/tst:app/web", "/ldo/tst/app:web"])
    error_message = "Two log groups whose names and stream names share a path should keep both streams."
  }

  assert {
    condition     = aws_cloudwatch_log_stream.this["/ldo/tst:app/web"].log_group_name == "/ldo/tst" && aws_cloudwatch_log_stream.this["/ldo/tst:app/web"].name == "app/web"
    error_message = "A stream should be made in its own log group, under its own name."
  }
}

run "data_protection_policy" {
  command = plan

  variables {
    log_groups = {
      "/ldo/tst/app" = {
        data_protection_policy = "{\"Name\":\"mask\",\"Version\":\"2021-06-01\",\"Statement\":[{\"DataIdentifier\":[\"arn:aws:dataprotection::aws:data-identifier/EmailAddress\"],\"Operation\":{\"Audit\":{\"FindingsDestination\":{}}}},{\"DataIdentifier\":[\"arn:aws:dataprotection::aws:data-identifier/EmailAddress\"],\"Operation\":{\"Deidentify\":{\"MaskConfig\":{}}}}]}"
      }
      "/ldo/tst/plain" = {}
    }
  }

  assert {
    condition     = toset(keys(aws_cloudwatch_log_data_protection_policy.this)) == toset(["/ldo/tst/app"]) && aws_cloudwatch_log_data_protection_policy.this["/ldo/tst/app"].log_group_name == "/ldo/tst/app"
    error_message = "Only a log group that is given a policy should get one."
  }

  assert {
    condition     = jsondecode(aws_cloudwatch_log_data_protection_policy.this["/ldo/tst/app"].policy_document).Name == "mask" && length(jsondecode(aws_cloudwatch_log_data_protection_policy.this["/ldo/tst/app"].policy_document).Statement) == 2
    error_message = "The policy should be written as given."
  }
}

run "outputs" {
  command = plan

  variables {
    log_groups = {
      "/ldo/tst/app" = {
        streams = ["web"]
        metric_filters = {
          errors = { pattern = "ERROR", metric_transformation = { name = "Errors", namespace = "ldo/tst" } }
        }
        subscription_filters = {
          all = { destination_arn = "arn:aws:lambda:eu-west-2:111122223333:function:forward" }
        }
      }
    }
  }

  assert {
    condition     = output.arns["/ldo/tst/app"] == "arn:aws:logs:eu-west-2:111122223333:log-group:/ldo/tst/app" && output.arns_with_wildcard["/ldo/tst/app"] == "arn:aws:logs:eu-west-2:111122223333:log-group:/ldo/tst/app:*"
    error_message = "arns should hold the plain ARN, and arns_with_wildcard the same ARN with :* on the end."
  }

  assert {
    condition     = output.names["/ldo/tst/app"] == "/ldo/tst/app" && output.log_groups["/ldo/tst/app"].retention_in_days == 90
    error_message = "names should hold the name, and log_groups the whole resource."
  }

  assert {
    condition     = output.metric_filter_ids["/ldo/tst/app:errors"] == "errors" && output.subscription_filter_ids["/ldo/tst/app:all"] == "cwlsf-1234567890" && output.stream_arns["/ldo/tst/app:web"] == "arn:aws:logs:eu-west-2:111122223333:log-group:/ldo/tst/app:log-stream:web"
    error_message = "The outputs for filters and streams should be keyed by log group and name."
  }
}

run "warns_without_log_groups" {
  command = plan

  variables {
    log_groups = {}
  }

  expect_failures = [check.has_log_groups]
}

run "warns_when_logs_never_expire" {
  command = plan

  variables {
    log_groups = {
      "/ldo/tst/app" = { retention_in_days = 0 }
    }
  }

  expect_failures = [check.logs_expire]

  assert {
    condition     = aws_cloudwatch_log_group.this["/ldo/tst/app"].retention_in_days == 0
    error_message = "A retention of 0 should be allowed."
  }
}

# The DELIVERY class has a retention of its own, so 0 is no reason to warn.
run "no_warning_for_the_retention_of_the_delivery_class" {
  command = plan

  variables {
    log_groups = {
      "/ldo/tst/app" = { log_group_class = "DELIVERY", retention_in_days = 0 }
    }
  }

  assert {
    condition     = aws_cloudwatch_log_group.this["/ldo/tst/app"].log_group_class == "DELIVERY"
    error_message = "log_group_class should pass through."
  }
}

# Makes a log group of one class, for the next two runs to ask for another.
run "makes_a_log_group" {
  command = apply

  providers = { aws = aws.applies }

  variables {
    log_groups = {
      "/ldo/tst/class" = { log_group_class = "INFREQUENT_ACCESS", retention_in_days = 30 }
    }
  }

  assert {
    condition     = aws_cloudwatch_log_group.this["/ldo/tst/class"].log_group_class == "INFREQUENT_ACCESS"
    error_message = "A new log group should be of the class asked for."
  }
}

run "warns_when_the_class_would_change" {
  command = plan

  providers = { aws = aws.applies }

  variables {
    log_groups = {
      "/ldo/tst/class" = { log_group_class = "STANDARD", retention_in_days = 60 }
    }
  }

  expect_failures = [check.log_group_class_applied]

  assert {
    condition     = aws_cloudwatch_log_group.this["/ldo/tst/class"].log_group_class == "INFREQUENT_ACCESS" && aws_cloudwatch_log_group.this["/ldo/tst/class"].retention_in_days == 60
    error_message = "An existing log group should keep its class, and take every other change."
  }
}

run "a_replaced_log_group_takes_the_new_class" {
  command = plan

  providers = { aws = aws.applies }

  plan_options {
    replace = [aws_cloudwatch_log_group.this["/ldo/tst/class"]]
  }

  variables {
    log_groups = {
      "/ldo/tst/class" = { log_group_class = "STANDARD" }
    }
  }

  assert {
    condition     = aws_cloudwatch_log_group.this["/ldo/tst/class"].log_group_class == "STANDARD"
    error_message = "A log group that is replaced on purpose should be made of the class asked for."
  }
}

run "refuses_a_name_with_a_colon" {
  command = plan

  variables {
    log_groups = { "/ldo/tst:app" = {} }
  }

  expect_failures = [var.log_groups]
}

run "refuses_a_name_aws_keeps_for_itself" {
  command = plan

  variables {
    log_groups = { "aws/lambda/app" = {} }
  }

  expect_failures = [var.log_groups]
}

run "refuses_a_name_prefix_with_a_space" {
  command = plan

  variables {
    log_groups = { "app" = { name_prefix = "/ldo/tst app-" } }
  }

  expect_failures = [var.log_groups]
}

run "refuses_a_retention_cloudwatch_does_not_have" {
  command = plan

  variables {
    log_groups = { "/ldo/tst/app" = { retention_in_days = 45 } }
  }

  expect_failures = [var.log_groups]
}

run "refuses_a_class_cloudwatch_does_not_have" {
  command = plan

  variables {
    log_groups = { "/ldo/tst/app" = { log_group_class = "ARCHIVE" } }
  }

  expect_failures = [var.log_groups]
}

run "refuses_a_metric_filter_on_infrequent_access" {
  command = plan

  variables {
    log_groups = {
      "/ldo/tst/app" = {
        log_group_class = "INFREQUENT_ACCESS"
        metric_filters  = { errors = { pattern = "ERROR", metric_transformation = { name = "Errors", namespace = "ldo/tst" } } }
      }
    }
  }

  expect_failures = [var.log_groups]
}

run "refuses_a_subscription_filter_on_infrequent_access" {
  command = plan

  variables {
    log_groups = {
      "/ldo/tst/app" = {
        log_group_class      = "INFREQUENT_ACCESS"
        subscription_filters = { all = { destination_arn = "arn:aws:lambda:eu-west-2:111122223333:function:forward" } }
      }
    }
  }

  expect_failures = [var.log_groups]
}

run "refuses_a_key_that_is_not_an_arn" {
  command = plan

  variables {
    log_groups = { "/ldo/tst/app" = { kms_key_id = "alias/logs" } }
  }

  expect_failures = [var.log_groups]
}

run "refuses_a_data_protection_policy_that_is_not_json" {
  command = plan

  variables {
    log_groups = { "/ldo/tst/app" = { data_protection_policy = "EmailAddress" } }
  }

  expect_failures = [var.log_groups]
}

run "refuses_a_data_protection_policy_with_one_statement" {
  command = plan

  variables {
    log_groups = {
      "/ldo/tst/app" = { data_protection_policy = "{\"Name\":\"mask\",\"Version\":\"2021-06-01\",\"Statement\":[{\"DataIdentifier\":[\"arn:aws:dataprotection::aws:data-identifier/EmailAddress\"],\"Operation\":{\"Audit\":{\"FindingsDestination\":{}}}}]}" }
    }
  }

  expect_failures = [var.log_groups]
}

run "refuses_a_stream_name_with_an_asterisk" {
  command = plan

  variables {
    log_groups = { "/ldo/tst/app" = { streams = ["web*"] } }
  }

  expect_failures = [var.log_groups]
}

run "refuses_a_filter_name_with_a_colon" {
  command = plan

  variables {
    log_groups = {
      "/ldo/tst/app" = { metric_filters = { "app:errors" = { pattern = "ERROR", metric_transformation = { name = "Errors", namespace = "ldo/tst" } } } }
    }
  }

  expect_failures = [var.log_groups]
}

run "refuses_a_metric_filter_without_a_pattern" {
  command = plan

  variables {
    log_groups = {
      "/ldo/tst/app" = { metric_filters = { errors = { pattern = null, metric_transformation = { name = "Errors", namespace = "ldo/tst" } } } }
    }
  }

  expect_failures = [var.log_groups]
}

run "refuses_a_metric_filter_without_a_metric" {
  command = plan

  variables {
    log_groups = {
      "/ldo/tst/app" = { metric_filters = { errors = { pattern = "ERROR", metric_transformation = null } } }
    }
  }

  expect_failures = [var.log_groups]
}

run "refuses_a_default_value_with_dimensions" {
  command = plan

  variables {
    log_groups = {
      "/ldo/tst/app" = {
        metric_filters = {
          errors = { pattern = "{ $.level = \"ERROR\" }", metric_transformation = { name = "Errors", namespace = "ldo/tst", default_value = 0, dimensions = { Service = "$.service" } } }
        }
      }
    }
  }

  expect_failures = [var.log_groups]
}

run "refuses_four_dimensions" {
  command = plan

  variables {
    log_groups = {
      "/ldo/tst/app" = {
        metric_filters = {
          errors = { pattern = "{ $.level = \"ERROR\" }", metric_transformation = { name = "Errors", namespace = "ldo/tst", dimensions = { A = "$.a", B = "$.b", C = "$.c", D = "$.d" } } }
        }
      }
    }
  }

  expect_failures = [var.log_groups]
}

run "takes_five_subscription_filters" {
  command = plan

  variables {
    log_groups = {
      "/ldo/tst/app" = {
        subscription_filters = {
          one   = { destination_arn = "arn:aws:lambda:eu-west-2:111122223333:function:one" }
          two   = { destination_arn = "arn:aws:lambda:eu-west-2:111122223333:function:two" }
          three = { destination_arn = "arn:aws:lambda:eu-west-2:111122223333:function:three" }
          four  = { destination_arn = "arn:aws:lambda:eu-west-2:111122223333:function:four" }
          five  = { destination_arn = "arn:aws:lambda:eu-west-2:111122223333:function:five" }
        }
      }
    }
  }

  assert {
    condition     = length(aws_cloudwatch_log_subscription_filter.this) == 5
    error_message = "A log group should take five subscription filters."
  }
}

run "refuses_six_subscription_filters" {
  command = plan

  variables {
    log_groups = {
      "/ldo/tst/app" = {
        subscription_filters = {
          one   = { destination_arn = "arn:aws:lambda:eu-west-2:111122223333:function:one" }
          two   = { destination_arn = "arn:aws:lambda:eu-west-2:111122223333:function:two" }
          three = { destination_arn = "arn:aws:lambda:eu-west-2:111122223333:function:three" }
          four  = { destination_arn = "arn:aws:lambda:eu-west-2:111122223333:function:four" }
          five  = { destination_arn = "arn:aws:lambda:eu-west-2:111122223333:function:five" }
          six   = { destination_arn = "arn:aws:lambda:eu-west-2:111122223333:function:six" }
        }
      }
    }
  }

  expect_failures = [var.log_groups]
}

run "refuses_a_destination_that_is_not_an_arn" {
  command = plan

  variables {
    log_groups = { "/ldo/tst/app" = { subscription_filters = { all = { destination_arn = "forward" } } } }
  }

  expect_failures = [var.log_groups]
}

run "refuses_a_distribution_cloudwatch_does_not_have" {
  command = plan

  variables {
    log_groups = {
      "/ldo/tst/app" = { subscription_filters = { all = { destination_arn = "arn:aws:kinesis:eu-west-2:111122223333:stream/logs", distribution = "RoundRobin" } } }
    }
  }

  expect_failures = [var.log_groups]
}

run "refuses_a_system_field_cloudwatch_does_not_have" {
  command = plan

  variables {
    log_groups = {
      "/ldo/tst/app" = { subscription_filters = { all = { destination_arn = "arn:aws:kinesis:eu-west-2:111122223333:stream/logs", emit_system_fields = ["@aws.partition"] } } }
    }
  }

  expect_failures = [var.log_groups]
}
