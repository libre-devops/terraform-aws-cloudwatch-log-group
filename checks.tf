# check blocks run after every plan and apply and emit a warning (without blocking) when an
# invariant is violated. They are the place to enforce module-wide consistency.

# The module does nothing without at least one log group.
check "has_log_groups" {
  assert {
    condition     = length(var.log_groups) > 0
    error_message = "No log_groups were supplied, so this module creates nothing."
  }
}

# Log events that never expire are stored, and charged for, for ever. The DELIVERY class has a fixed
# retention, whatever is asked for.
check "logs_expire" {
  assert {
    condition     = alltrue([for g in values(var.log_groups) : g.retention_in_days != 0 || g.log_group_class == "DELIVERY"])
    error_message = "A log group has retention_in_days = 0, so its log events never expire and the cost of storing them only grows. Fine for logs that have to be kept for ever."
  }
}

# The class of a log group cannot change, so the module leaves an existing one alone. ESSENTIALS is
# the new name of INFREQUENT_ACCESS.
check "log_group_class_applied" {
  assert {
    condition = alltrue([
      for name, g in var.log_groups : replace(aws_cloudwatch_log_group.this[name].log_group_class, "ESSENTIALS", "INFREQUENT_ACCESS") == replace(g.log_group_class, "ESSENTIALS", "INFREQUENT_ACCESS")
    ])
    error_message = "A log group exists with another log_group_class than the one asked for, and keeps it: AWS cannot change the class of a log group. To move it, replace the log group (terraform apply -replace), which deletes its log events."
  }
}
