output "metric_filter_ids" {
  description = "Map of \"log group:filter\" to the id of the metric filter."
  value       = module.logs.metric_filter_ids
}

output "names" {
  description = "Map of log_groups key to the log group's name."
  value       = module.logs.names
}

output "retention_in_days" {
  description = "Map of log_groups key to the days its log events are kept."
  value       = { for name, g in module.logs.log_groups : name => g.retention_in_days }
}
