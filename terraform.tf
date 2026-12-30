terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  required_providers {
    # emit_system_fields and apply_on_transformed_logs of a subscription filter came in 6.28.0.
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.28.0, < 7.0.0"
    }
  }
}
