<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

A log group encrypted with a KMS key whose policy lets CloudWatch Logs use it for that log group only,
with a metric filter that counts errors, a stream, and a data protection policy that masks email
addresses. The statement in the key's policy is the module's `kms_key_policy_statements`, so the key and
the log group are made in one apply. `write_policy_json` and `read_policy_json` are the IAM policies for
what writes to the log group and for whoever reads it. The environment comes from the Terraform
workspace (`terraform.workspace`), not a variable. Run it with `just e2e complete`, which applies the
stack then always destroys it.

The KMS key stays pending deletion for 30 days after a destroy, which costs nothing.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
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
```

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | >= 6.28.0, < 7.0.0 |

## Providers

No providers.

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_kms"></a> [kms](#module\_kms) | libre-devops/kms-key/aws | ~> 6.0 |
| <a name="module_logs"></a> [logs](#module\_logs) | ../../ | n/a |
| <a name="module_tags"></a> [tags](#module\_tags) | libre-devops/tags/aws | ~> 6.0 |

## Resources

No resources.

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_deployed_branch"></a> [deployed\_branch](#input\_deployed\_branch) | Git branch the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_branch. | `string` | `""` | no |
| <a name="input_deployed_repo"></a> [deployed\_repo](#input\_deployed\_repo) | Repository URL the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_repo. | `string` | `""` | no |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short AWS region code used in resource names (for example euw2). | `string` | `"euw2"` | no |
| <a name="input_regions"></a> [regions](#input\_regions) | Map of short region codes to AWS region names. | `map(string)` | <pre>{<br/>  "eun1": "eu-north-1",<br/>  "euw1": "eu-west-1",<br/>  "euw2": "eu-west-2",<br/>  "use1": "us-east-1"<br/>}</pre> | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in resource names. | `string` | `"ldo"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_metric_filter_ids"></a> [metric\_filter\_ids](#output\_metric\_filter\_ids) | Map of "log group:filter" to the id of the metric filter. |
| <a name="output_names"></a> [names](#output\_names) | Map of log\_groups key to the log group's name. |
| <a name="output_read_policy_json"></a> [read\_policy\_json](#output\_read\_policy\_json) | IAM policy, as JSON, for whoever reads and queries the log group. |
| <a name="output_retention_in_days"></a> [retention\_in\_days](#output\_retention\_in\_days) | Map of log\_groups key to the days its log events are kept. |
| <a name="output_write_policy_json"></a> [write\_policy\_json](#output\_write\_policy\_json) | IAM policy, as JSON, for what writes to the log group. |
<!-- END_TF_DOCS -->
