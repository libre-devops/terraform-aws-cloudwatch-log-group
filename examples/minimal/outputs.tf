output "names" {
  description = "Map of log_groups key to the log group's name."
  value       = module.logs.names
}
