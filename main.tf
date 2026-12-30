# CloudWatch Logs log groups keyed by name, with their metric filters, subscription filters, streams
# and data protection policy. Log events expire after 90 days unless a log group says otherwise.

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
  kms_key_id                  = each.value.kms_key_id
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
