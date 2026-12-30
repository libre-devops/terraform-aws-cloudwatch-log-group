locals {
  region = lookup(var.regions, var.loc, "eu-west-2")
}

# Minimal call: one log group, required inputs only. Its log events expire after 90 days and are
# encrypted with a key that CloudWatch Logs holds. The environment comes from the Terraform
# workspace (terraform.workspace), not a variable.
module "logs" {
  source = "../../"

  log_groups = {
    "/${var.short}/${terraform.workspace}/minimal" = {}
  }
}
