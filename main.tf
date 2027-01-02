# CloudWatch Logs log groups keyed by name, with their metric filters, subscription filters, streams
# and data protection policy. Log events expire after 90 days unless a log group says otherwise. The
# module also writes the IAM policies for what writes to a log group and what reads it, and the
# statement that lets CloudWatch Logs use a key of your own.

data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

data "aws_region" "current" {
  region = var.region
}

locals {
  # Everything inside a log group is keyed "<log group>:<name>". A log group name can hold a forward
  # slash but never a colon, and nor can the name of a filter or a stream, so no two pairs make the
  # same key.
  metric_filters = merge([
    for group, g in var.log_groups : {
      for name, filter in g.metric_filters : "${group}:${name}" => merge(filter, { log_group = group, name = name })
    }
  ]...)

  subscription_filters = merge([
    for group, g in var.log_groups : {
      for name, filter in g.subscription_filters : "${group}:${name}" => merge(filter, { log_group = group, name = name })
    }
  ]...)

  streams = merge([
    for group, g in var.log_groups : {
      for name in g.streams : "${group}:${name}" => { log_group = group, name = name }
    }
  ]...)
}

# The map key is the name, unless name_prefix asks AWS for a generated one: the provider takes one
# or the other.
resource "aws_cloudwatch_log_group" "this" {
  for_each = var.log_groups

  region = var.region
  tags   = merge(var.tags, each.value.tags)

  name        = each.value.name_prefix == null ? each.key : null
  name_prefix = each.value.name_prefix

  retention_in_days           = each.value.retention_in_days
  log_group_class             = each.value.log_group_class
  kms_key_id                  = lookup(var.kms_key_ids, each.key, each.value.kms_key_id)
  deletion_protection_enabled = each.value.deletion_protection_enabled
  skip_destroy                = each.value.skip_destroy

  # AWS answers ESSENTIALS for a group made as INFREQUENT_ACCESS. The provider would replace the log
  # group for that, and its log events would go with it.
  lifecycle {
    ignore_changes = [log_group_class]
  }
}

resource "aws_cloudwatch_log_metric_filter" "this" {
  for_each = local.metric_filters

  region         = var.region
  log_group_name = aws_cloudwatch_log_group.this[each.value.log_group].name

  name                      = each.value.name
  pattern                   = each.value.pattern
  apply_on_transformed_logs = each.value.apply_on_transformed_logs

  metric_transformation {
    name          = each.value.metric_transformation.name
    namespace     = each.value.metric_transformation.namespace
    value         = each.value.metric_transformation.value
    default_value = each.value.metric_transformation.default_value
    dimensions    = each.value.metric_transformation.dimensions
    unit          = each.value.metric_transformation.unit
  }
}

resource "aws_cloudwatch_log_subscription_filter" "this" {
  for_each = local.subscription_filters

  region         = var.region
  log_group_name = aws_cloudwatch_log_group.this[each.value.log_group].name

  name                      = each.value.name
  destination_arn           = each.value.destination_arn
  filter_pattern            = each.value.filter_pattern
  role_arn                  = each.value.role_arn
  distribution              = each.value.distribution
  emit_system_fields        = each.value.emit_system_fields
  apply_on_transformed_logs = each.value.apply_on_transformed_logs
}

resource "aws_cloudwatch_log_data_protection_policy" "this" {
  for_each = { for name, g in var.log_groups : name => g.data_protection_policy if g.data_protection_policy != null }

  region          = var.region
  log_group_name  = aws_cloudwatch_log_group.this[each.key].name
  policy_document = each.value
}

resource "aws_cloudwatch_log_stream" "this" {
  for_each = local.streams

  region         = var.region
  log_group_name = aws_cloudwatch_log_group.this[each.value.log_group].name
  name           = each.value.name
}

# --- The policy of a key that encrypts a log group ---------------------------------------------------

locals {
  region     = data.aws_region.current.region
  arn_prefix = "arn:${data.aws_partition.current.partition}:logs:${local.region}:${data.aws_caller_identity.current.account_id}:log-group:"

  # Nothing here may use aws_cloudwatch_log_group.this or kms_key_ids: a key made with these statements
  # has to exist before the log group does. In a key policy the resource * is the key itself. An
  # encryption context is a string, also when it holds an ARN, so its test is a string test.
  # https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/encrypt-log-data-kms.html
  kms_key_policy_statements = {
    for name, g in var.log_groups : name => [{
      sid        = "CloudWatchLogsUseKey${substr(sha256(name), 0, 8)}"
      effect     = "Allow"
      actions    = ["kms:Encrypt", "kms:Decrypt", "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:Describe*"]
      resources  = ["*"]
      principals = [{ type = "Service", identifiers = ["logs.${local.region}.amazonaws.com"] }]
      conditions = [{
        test     = g.name_prefix == null ? "StringEquals" : "StringLike"
        variable = "kms:EncryptionContext:aws:logs:arn"
        values   = [g.name_prefix == null ? "${local.arn_prefix}${name}" : "${local.arn_prefix}${g.name_prefix}*"]
      }]
    }]
  }
}

# --- The IAM policies of what writes to a log group and what reads it ---------------------------------

locals {
  # Written from the name, so that a plan shows what a policy covers. Only the log group itself has a
  # name that AWS made up.
  arns = {
    for name, g in var.log_groups : name => g.name_prefix == null ? "${local.arn_prefix}${name}" : aws_cloudwatch_log_group.this[name].arn
  }

  # The key of each log group, in a list that is empty without one. A string made of null is an error and
  # a string made of an ARN that is not known yet is not, so a plan can tell the two apart.
  key_arns = {
    for name, g in var.log_groups : name => [
      for arn in [lookup(var.kms_key_ids, name, g.kms_key_id)] : arn if can(length(["${arn}/"]))
    ]
  }

  # The log groups in each policy: one policy for each log group, and * for all of them, which no log
  # group can be called.
  policy_log_groups = merge(
    { "*" = keys(var.log_groups) },
    { for name in keys(var.log_groups) : name => [name] }
  )
  policy_keys = {
    for policy, names in local.policy_log_groups : policy => distinct(flatten([for name in names : local.key_arns[name]]))
  }
  through_logs = { StringEquals = { "kms:ViaService" = "logs.${local.region}.amazonaws.com" } }

  # A stream, and so an event, is written below the log group: the ARN with :* on the end. jsonencode is
  # never null, even when a key is not known until apply, so another module can tell at plan that it was
  # given a policy.
  # https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/iam-identity-based-access-control-cwl.html
  write_policies = {
    for policy, names in local.policy_log_groups : policy => jsonencode({
      Version = "2012-10-17"
      Statement = concat(
        [{
          Sid      = "WriteLogEvents"
          Effect   = "Allow"
          Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
          Resource = [for name in names : "${local.arns[name]}:*"]
        }],
        [
          for keys in [local.policy_keys[policy]] : {
            Sid       = "EncryptLogEvents"
            Effect    = "Allow"
            Action    = ["kms:Decrypt", "kms:DescribeKey", "kms:GenerateDataKey"]
            Resource  = keys
            Condition = local.through_logs
          } if length(keys) > 0
        ]
      )
    })
  }

  # logs:StopQuery takes no resource, so it stands alone.
  # https://docs.aws.amazon.com/service-authorization/latest/reference/list_amazoncloudwatchlogs.html
  read_policies = {
    for policy, names in local.policy_log_groups : policy => jsonencode({
      Version = "2012-10-17"
      Statement = concat(
        [
          {
            Sid    = "ReadLogEvents"
            Effect = "Allow"
            Action = [
              "logs:DescribeLogStreams",
              "logs:FilterLogEvents",
              "logs:GetLogEvents",
              "logs:GetLogGroupFields",
              "logs:GetLogRecord",
              "logs:GetQueryResults",
              "logs:StartQuery",
            ]
            Resource = flatten([for name in names : [local.arns[name], "${local.arns[name]}:*"]])
          },
          {
            Sid      = "StopQueries"
            Effect   = "Allow"
            Action   = ["logs:StopQuery"]
            Resource = ["*"]
          },
        ],
        [
          for keys in [local.policy_keys[policy]] : {
            Sid       = "DecryptLogEvents"
            Effect    = "Allow"
            Action    = ["kms:Decrypt"]
            Resource  = keys
            Condition = local.through_logs
          } if length(keys) > 0
        ]
      )
    })
  }
}
