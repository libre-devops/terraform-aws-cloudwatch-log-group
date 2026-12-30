# The retention default of this module's log groups. In an HCP Terraform or Terraform Enterprise policy set it checks
# every aws_cloudwatch_log_group in a plan, whichever module or resource block it comes from.
policy {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.28.0, < 7.0.0"
    }
  }
}

resource_policy "aws_cloudwatch_log_group" "logs_expire" {
  enforcement_level = "advisory"

  enforce {
    # Left out or 0, log events never expire.
    condition     = attrs.retention_in_days != null ? attrs.retention_in_days > 0 : false
    error_message = "Set retention_in_days to a number of days and not to 0, so that log events expire and the cost of storing them stops growing. Ignore this for logs that have to be kept for ever, and for the DELIVERY class, which has a fixed retention."
  }
}
