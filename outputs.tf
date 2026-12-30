output "arns" {
  description = "Map of log group name to ARN, with no :* on the end. This is what other modules take as the log group."
  value       = { for name, g in aws_cloudwatch_log_group.this : name => g.arn }
}

output "arns_with_wildcard" {
  description = "Map of log group name to ARN with :* on the end, which covers the log group's streams. This is what an IAM policy takes to let something create streams and write log events."
  value       = { for name, g in aws_cloudwatch_log_group.this : name => "${g.arn}:*" }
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

output "stream_arns" {
  description = "Map of \"log group:stream\" to the ARN of the log stream."
  value       = { for key, s in aws_cloudwatch_log_stream.this : key => s.arn }
}

output "subscription_filter_ids" {
  description = "Map of \"log group:filter\" to the provider's id for the subscription filter, which is the same for every filter of one log group."
  value       = { for key, f in aws_cloudwatch_log_subscription_filter.this : key => f.id }
}
