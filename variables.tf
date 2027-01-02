variable "kms_key_ids" {
  description = <<-EOT
    Map of log group name to the ARN of the KMS key that encrypts it, for a key made in the same apply with
    this module's kms_key_policy_statements in its policy. It is not in log_groups because the key's policy
    is worked out from log_groups, and Terraform refuses the circle. A key that exists already can go in
    kms_key_id on the log group instead.
  EOT
  type        = map(string)
  default     = {}
  nullable    = false

  # These look at log_groups too. They are here and not on log_groups, because a validation there that
  # reads this variable would bring back the circle.
  validation {
    condition     = length(setsubtract(keys(var.kms_key_ids), keys(var.log_groups))) == 0
    error_message = "Each key of kms_key_ids must be the name of a log group in log_groups."
  }

  validation {
    condition     = alltrue([for arn in values(var.kms_key_ids) : can(regex("^arn:[^:]+:kms:", arn))])
    error_message = "Each value of kms_key_ids must be the ARN of a KMS key (the arns output of libre-devops/kms-key/aws), not its id or alias."
  }

  validation {
    condition     = alltrue([for name in keys(var.kms_key_ids) : try(var.log_groups[name].kms_key_id == null, true)])
    error_message = "A log group has its key twice: set kms_key_id on the log group or an entry in kms_key_ids, not both."
  }
}

variable "log_groups" {
  description = <<-EOT
    CloudWatch Logs log groups to create, keyed by log group name. A name is 1 to 512 letters,
    digits, underscores, hyphens, forward slashes, periods and number signs, and does not start
    with aws/ (/aws/ is fine). With name_prefix set, AWS gets a generated name that begins with the
    prefix, and the key only names the log group in this module and its outputs.

    Defaults, each of which can be changed for a log group:
    - retention_in_days = 90. Without a retention, CloudWatch keeps log events, and charges for
      them, for ever. Takes 1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096,
      1827, 2192, 2557, 2922, 3288 or 3653, or 0 for never expire.
    - log_group_class = STANDARD, the class with every feature. INFREQUENT_ACCESS costs less to write
      to and takes no metric or subscription filters. AWS now calls it ESSENTIALS, a name that
      versions of the aws provider up to 6.75.0 do not take. DELIVERY is only for Lambda logs on
      their way to S3 or Firehose, and has a fixed retention. The class of a log group cannot change:
      the module leaves an existing log group as it is and warns when another class is asked for.
    - deletion_protection_enabled = false and skip_destroy = false, so that the run that made a log
      group can remove it. deletion_protection_enabled = true makes AWS refuse to delete the log
      group. skip_destroy = true leaves the log group in the account when Terraform destroys it.
    - kms_key_id unset: CloudWatch Logs encrypts log data with a key of its own. Give the ARN of a
      symmetric KMS key to use yours. Its key policy has to let the Logs service of the Region use it,
      which kms_key_policy_statements does. A key made in the same apply goes in kms_key_ids.

    METRIC FILTERS: metric_filters, keyed by filter name, turn log events that match pattern into a
    CloudWatch metric; pattern "" matches every event. metric_transformation takes the metric's name
    and namespace, with optional value (1, which counts the events), default_value (sent when
    nothing matches), unit, and up to three dimensions. A metric takes a default_value or
    dimensions, not both.

    SUBSCRIPTION FILTERS: subscription_filters, keyed by filter name and at most five to a log group,
    send log events that match filter_pattern (every event when unset) to destination_arn: a Kinesis
    data stream, a Firehose stream, a Lambda function or a CloudWatch Logs destination. role_arn is
    the role that CloudWatch Logs writes to a stream with; a Lambda function and a destination in
    another account take none. distribution is ByLogStream or Random, and counts only for a Kinesis
    data stream. emit_system_fields adds @aws.account, @aws.region or @source.log to what is sent
    (@source.log needs version 6.56.0 of the aws provider).

    apply_on_transformed_logs = true makes a filter read the log events as a log transformer left
    them, on a log group that has one.

    data_protection_policy is a JSON string that finds and masks sensitive data in new log events.
    It holds two statements with the same data identifiers: one that audits and one that masks.
    streams names log streams to create; most writers create their own. tags are added to the
    module's tags.
  EOT
  type = map(object({
    name_prefix                 = optional(string)
    retention_in_days           = optional(number, 90)
    log_group_class             = optional(string, "STANDARD")
    kms_key_id                  = optional(string)
    deletion_protection_enabled = optional(bool, false)
    skip_destroy                = optional(bool, false)

    data_protection_policy = optional(string)
    streams                = optional(set(string), [])

    metric_filters = optional(map(object({
      pattern                   = string
      apply_on_transformed_logs = optional(bool, false)

      metric_transformation = object({
        name          = string
        namespace     = string
        value         = optional(string, "1")
        default_value = optional(number)
        dimensions    = optional(map(string), {})
        unit          = optional(string, "None")
      })
    })), {})

    subscription_filters = optional(map(object({
      destination_arn           = string
      filter_pattern            = optional(string, "")
      role_arn                  = optional(string)
      distribution              = optional(string, "ByLogStream")
      emit_system_fields        = optional(set(string), [])
      apply_on_transformed_logs = optional(bool, false)
    })), {})

    tags = optional(map(string), {})
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for name in keys(var.log_groups) : can(regex("^[0-9A-Za-z_./#-]{1,512}$", name)) && !startswith(name, "aws/")])
    error_message = "Each log group name must be 1 to 512 letters, digits, underscores, hyphens, forward slashes, periods and number signs, and must not start with aws/ (/aws/ is fine)."
  }

  validation {
    condition     = alltrue([for g in values(var.log_groups) : g.name_prefix == null ? true : can(regex("^[0-9A-Za-z_./#-]{1,483}$", g.name_prefix)) && !startswith(g.name_prefix, "aws/")])
    error_message = "name_prefix must be 1 to 483 letters, digits, underscores, hyphens, forward slashes, periods and number signs, and must not start with aws/. Leave it unset to use the map key as the name."
  }

  validation {
    condition = alltrue([
      for g in values(var.log_groups) : contains([0, 1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], g.retention_in_days)
    ])
    error_message = "retention_in_days must be 1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288 or 3653, or 0 for never expire."
  }

  validation {
    condition     = alltrue([for g in values(var.log_groups) : contains(["STANDARD", "INFREQUENT_ACCESS", "ESSENTIALS", "DELIVERY"], g.log_group_class)])
    error_message = "log_group_class must be STANDARD, INFREQUENT_ACCESS, ESSENTIALS or DELIVERY."
  }

  validation {
    condition = alltrue([
      for g in values(var.log_groups) : !contains(["INFREQUENT_ACCESS", "ESSENTIALS"], g.log_group_class) || length(g.metric_filters) + length(g.subscription_filters) == 0
    ])
    error_message = "A log group of the INFREQUENT_ACCESS (ESSENTIALS) class takes no metric_filters and no subscription_filters. Use STANDARD, or leave the filters out."
  }

  validation {
    condition     = alltrue([for g in values(var.log_groups) : g.kms_key_id == null ? true : can(regex("^arn:[^:]+:kms:", g.kms_key_id))])
    error_message = "kms_key_id must be the ARN of a KMS key, not its id or alias."
  }

  validation {
    condition     = alltrue([for g in values(var.log_groups) : g.data_protection_policy == null ? true : try(length(jsondecode(g.data_protection_policy).Statement) == 2, false)])
    error_message = "data_protection_policy must be a JSON data protection policy with two statements, one with an Audit operation and one with a Deidentify operation (use jsonencode)."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.log_groups) : [for name in g.streams : can(regex("^[^:*]{1,512}$", name))]]))
    error_message = "Each name in streams must be 1 to 512 characters, with no colon and no asterisk."
  }

  validation {
    condition = alltrue(flatten([
      for g in values(var.log_groups) : [for name in concat(keys(g.metric_filters), keys(g.subscription_filters)) : can(regex("^[^:*]{1,512}$", name))]
    ]))
    error_message = "Each name of a metric or subscription filter must be 1 to 512 characters, with no colon and no asterisk."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.log_groups) : [for f in values(g.metric_filters) : f.pattern != null && f.metric_transformation != null]]))
    error_message = "Each metric filter needs a pattern (\"\" matches every log event) and a metric_transformation."
  }

  validation {
    condition = alltrue(flatten([
      for g in values(var.log_groups) : [
        for f in values(g.metric_filters) : f.metric_transformation == null ? true : length(f.metric_transformation.dimensions) <= 3 && (f.metric_transformation.default_value == null || length(f.metric_transformation.dimensions) == 0)
      ]
    ]))
    error_message = "A metric_transformation takes up to three dimensions, or a default_value, not both."
  }

  validation {
    condition     = alltrue([for g in values(var.log_groups) : length(g.subscription_filters) <= 5])
    error_message = "A log group takes at most five subscription filters."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.log_groups) : [for f in values(g.subscription_filters) : can(regex("^arn:[^:]+:[^:]+:", f.destination_arn))]]))
    error_message = "Each subscription filter needs a destination_arn: the ARN of a Kinesis data stream, a Firehose stream, a Lambda function or a CloudWatch Logs destination."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.log_groups) : [for f in values(g.subscription_filters) : contains(["ByLogStream", "Random"], f.distribution)]]))
    error_message = "distribution must be ByLogStream or Random."
  }

  validation {
    condition     = alltrue(flatten([for g in values(var.log_groups) : [for f in values(g.subscription_filters) : [for field in f.emit_system_fields : contains(["@aws.account", "@aws.region", "@source.log"], field)]]]))
    error_message = "emit_system_fields takes @aws.account, @aws.region and @source.log."
  }
}

variable "region" {
  description = "Region to create the log groups in. Unset means the provider's region."
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags to apply to the log groups."
  type        = map(string)
  default     = {}
  nullable    = false
}
