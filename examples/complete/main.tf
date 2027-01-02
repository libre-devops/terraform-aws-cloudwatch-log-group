locals {
  region = lookup(var.regions, var.loc, "eu-west-2")

  key_name  = "kms-${var.short}-${var.loc}-${terraform.workspace}-logs-001"
  log_group = "/${var.short}/${terraform.workspace}/complete"

  # What the data protection policy finds and masks. Both of its statements take the same list.
  masked_data = ["arn:aws:dataprotection::aws:data-identifier/EmailAddress"]
}

module "tags" {
  source  = "libre-devops/tags/aws"
  version = "~> 6.0"

  environment = "prd"
  cost_centre = "1888/67"
  owner       = "platform@example.com"

  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo

  additional_tags = {
    Application = "terraform-aws-cloudwatch-log-group"
    ManagedBy   = "Terraform"
  }
}

# The key that CloudWatch Logs encrypts the log group with. IAM cannot grant a service, so the key's own
# policy does: the module writes the statement, for this log group only.
module "kms" {
  source  = "libre-devops/kms-key/aws"
  version = "~> 6.0"

  region = local.region
  tags   = module.tags.tags

  kms_keys = {
    (local.key_name) = {
      description       = "CloudWatch Logs log groups for ${var.short} in ${terraform.workspace}."
      policy_statements = module.logs.kms_key_policy_statements[local.log_group]
    }
  }
}

# Complete call: a log group encrypted with that key, with a metric that counts errors, a stream and
# a policy that masks email addresses.
module "logs" {
  source = "../../"

  region = local.region
  tags   = module.tags.tags

  # Beside log_groups, because the key's policy is worked out from log_groups.
  kms_key_ids = { (local.log_group) = module.kms.arns[local.key_name] }

  log_groups = {
    (local.log_group) = {
      retention_in_days = 30
      streams           = ["app"]

      # Counts the log events that hold the word ERROR, and sends 0 when none of them does.
      metric_filters = {
        errors = {
          pattern = "ERROR"

          metric_transformation = {
            name          = "Errors"
            namespace     = "${var.short}/${terraform.workspace}"
            default_value = 0
            unit          = "Count"
          }
        }
      }

      # The first statement finds email addresses, the second masks them. Findings are counted in a
      # metric; FindingsDestination can also send a report of them to a log group, bucket or stream.
      data_protection_policy = jsonencode({
        Name        = "mask-email-addresses"
        Description = "Masks email addresses in log events."
        Version     = "2021-06-01"
        Statement = [
          {
            Sid            = "audit-policy"
            DataIdentifier = local.masked_data
            Operation      = { Audit = { FindingsDestination = {} } }
          },
          {
            Sid            = "redact-policy"
            DataIdentifier = local.masked_data
            Operation      = { Deidentify = { MaskConfig = {} } }
          },
        ]
      })

      tags = { Data = "Logs" }
    }
  }
}
