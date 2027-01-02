output "arns" {
  description = "Map of log group name to ARN, with no :* on the end. This is what other modules take as the log group."
  value       = { for name, g in aws_cloudwatch_log_group.this : name => g.arn }
}

output "arns_with_wildcard" {
  description = "Map of log group name to ARN with :* on the end, which covers the log group's streams. This is what an IAM policy takes to let something create streams and write log events."
  value       = { for name, g in aws_cloudwatch_log_group.this : name => "${g.arn}:*" }
}

output "kms_key_policy_statements" {
  description = "Map of log group name to the statement that the policy of a customer managed key needs to encrypt that log group, in a list, in the shape of policy_statements in libre-devops/kms-key/aws. Written from names, so the key can be made in the same apply and given in kms_key_ids. For one key and several log groups, put the lists together: each log group's Sid is its own."
  value       = local.kms_key_policy_statements
}

output "log_groups" {
  description = "Map of log group name to the whole aws_cloudwatch_log_group resource."
  value       = aws_cloudwatch_log_group.this
}

output "metric_filter_ids" {
  description = "Map of \"log group:filter\" to the id of the metric filter, which is its name."
  value       = { for key, f in aws_cloudwatch_log_metric_filter.this : key => f.id }
}

output "names" {
  description = "Map of log_groups key to the log group's name in AWS, which is the key again unless name_prefix is set. A value from here orders what uses it after the log group."
  value       = { for name, g in aws_cloudwatch_log_group.this : name => g.name }
}

output "read_policy_json" {
  description = "IAM policy, as JSON, that lets its holder read the log events of every log group of this module, query them with CloudWatch Logs Insights, and decrypt with their customer keys through CloudWatch Logs. Masked data stays masked. Null without log groups."
  value       = length(var.log_groups) == 0 ? null : local.read_policies["*"]
}

output "read_policy_json_by_log_group" {
  description = "Map of log group name to an IAM policy, as JSON, that lets its holder read that log group only."
  value       = { for name in keys(var.log_groups) : name => local.read_policies[name] }
}

output "stream_arns" {
  description = "Map of \"log group:stream\" to the ARN of the log stream."
  value       = { for key, s in aws_cloudwatch_log_stream.this : key => s.arn }
}

output "subscription_filter_ids" {
  description = "Map of \"log group:filter\" to the provider's id for the subscription filter, which is the same for every filter of one log group."
  value       = { for key, f in aws_cloudwatch_log_subscription_filter.this : key => f.id }
}

output "write_policy_json" {
  description = "IAM policy, as JSON, that lets its holder create log streams and write log events in every log group of this module, and use their customer keys through CloudWatch Logs. It creates no log group and reads nothing. Null without log groups."
  value       = length(var.log_groups) == 0 ? null : local.write_policies["*"]
}

output "write_policy_json_by_log_group" {
  description = "Map of log group name to an IAM policy, as JSON, that lets its holder write to that log group only."
  value       = { for name in keys(var.log_groups) : name => local.write_policies[name] }
}
