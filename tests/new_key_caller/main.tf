# Test helper, not part of the module: a caller that makes the key of a log group in the same apply as the
# log group, with the module's own statements in the key's policy, and that attaches the module's policies
# in that apply as well. Terraform refuses it as a cycle if the statements wait for the log group or for
# its key. Used by tests/new_key.tftest.hcl.

terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  # Declared here so that the test's mocked provider is the one used. Without it Terraform starts
  # the real provider, which looks for credentials.
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}

module "kms" {
  source  = "libre-devops/kms-key/aws"
  version = "~> 6.0"

  kms_keys = {
    "kms-ldo-tst-logs" = {
      policy_statements = flatten(values(module.logs.kms_key_policy_statements))
    }
  }
}

module "logs" {
  source = "../../"

  log_groups = {
    "/ldo/tst/app" = {}
    "generated"    = { name_prefix = "/ldo/tst/generated-" }
  }

  kms_key_ids = {
    "/ldo/tst/app" = module.kms.arns["kms-ldo-tst-logs"]
    "generated"    = module.kms.arns["kms-ldo-tst-logs"]
  }
}

locals {
  policies = {
    read      = module.logs.read_policy_json
    read-one  = module.logs.read_policy_json_by_log_group["/ldo/tst/app"]
    write     = module.logs.write_policy_json
    write-one = module.logs.write_policy_json_by_log_group["/ldo/tst/app"]
  }
}

# As in libre-devops/iam-role/aws, for_each needs to know at plan that there is a policy.
resource "terraform_data" "attached" {
  for_each = { for name, json in local.policies : name => json if json != null }

  input = each.value
}

output "attached" {
  value = { for name, policy in terraform_data.attached : name => jsondecode(policy.output) }
}

output "key_policy" {
  value = jsondecode(module.kms.kms_keys["kms-ldo-tst-logs"].policy)
}

output "log_group_keys" {
  value = { for name, g in module.logs.log_groups : name => g.kms_key_id }
}
