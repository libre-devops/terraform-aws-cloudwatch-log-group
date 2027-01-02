output "metric_filter_ids" {
  description = "Map of \"log group:filter\" to the id of the metric filter."
  value       = module.logs.metric_filter_ids
}

output "names" {
  description = "Map of log_groups key to the log group's name."
  value       = module.logs.names
}

# The policies have the account id in them, so a plan does not print them.
output "read_policy_json" {
  description = "IAM policy, as JSON, for whoever reads and queries the log group."
  value       = module.logs.read_policy_json
  sensitive   = true
}

output "retention_in_days" {
  description = "Map of log_groups key to the days its log events are kept."
  value       = { for name, g in module.logs.log_groups : name => g.retention_in_days }
}

output "write_policy_json" {
  description = "IAM policy, as JSON, for what writes to the log group."
  value       = module.logs.write_policy_json
  sensitive   = true
}
