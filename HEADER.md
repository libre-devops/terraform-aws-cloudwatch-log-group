<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform AWS CloudWatch Log Group

CloudWatch Logs log groups keyed by name, with a retention, their filters, streams and data masking.

[![CI](https://github.com/libre-devops/terraform-aws-cloudwatch-log-group/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-aws-cloudwatch-log-group/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-aws-cloudwatch-log-group?sort=semver&label=release)](https://github.com/libre-devops/terraform-aws-cloudwatch-log-group/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-aws-cloudwatch-log-group)](./LICENSE)

---

## Overview

A log group is where CloudWatch Logs keeps log events. There is nothing to create above it: it
belongs to a Region of an account, and a path in its name does the grouping. The key of the
`log_groups` map is the log group's name, and each one is built with these defaults:

| Setting | Default | Why |
|---------|---------|-----|
| `retention_in_days` | 90 | Without a retention, CloudWatch keeps log events, and charges for them, for ever. 0 asks for that, and the module warns at plan. |
| `log_group_class` | `STANDARD` | The class with every feature. |
| `kms_key_id` | unset | Log data is encrypted at rest in any case, with a key that CloudWatch Logs manages. A key of your own is a choice. |
| `deletion_protection_enabled` | false | The run that made a log group can remove it. |
| `skip_destroy` | false | `terraform destroy` deletes the log group, and leaves nothing behind in the account. |

The outputs are maps by log group name. `arns` is what other modules take as the log group,
`arns_with_wildcard` is what an IAM policy takes, `names` holds the names and `log_groups` the whole
resources. `metric_filter_ids`, `subscription_filter_ids` and `stream_arns` are keyed
`<log group>:<name>`.

### Retention

`retention_in_days` takes
[the values CloudWatch has](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_PutRetentionPolicy.html):
1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288 and
3653, and 0 for never expire. Expired log events are usually deleted within 72 hours. An
account-level retention policy, if there is one, wins over the log group's own.

### Encryption

CloudWatch Logs
[always encrypts log data at rest](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/encrypt-log-data-kms.html).
`kms_key_id` takes the ARN of a symmetric KMS key of your own, for log events that arrive from then
on. You then decide who can use the key, and log events cannot be read once it is disabled or
deleted. Its key policy has to let `logs.<region>.amazonaws.com` use it: the
[complete example](./examples/complete) has the statement, limited to log groups of the account.
Whoever creates the log group needs `kms:DescribeKey` on the key.

### Log classes

`INFREQUENT_ACCESS` costs less to write to and
[leaves features out](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/CloudWatch_Logs_Log_Classes.html):
metric filters, subscription filters, Live Tail and reading with `GetLogEvents` among them.
CloudWatch Logs Insights still queries it. `DELIVERY` is only for Lambda logs on their way to S3 or
Firehose, and ignores `retention_in_days`.

The class of a log group cannot change, and the provider would delete the log group to make a new
one. The module leaves it as it is instead, and warns at plan. `terraform apply -replace` moves it,
and its log events are lost.

AWS has renamed `INFREQUENT_ACCESS` to `ESSENTIALS`, and answers with the new name from December
2026. Versions of the provider up to 6.75.0 take only the old one. To the module the two are one
class, so the rename does not replace a log group.

### Filters

A metric filter turns log events that match a
[pattern](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/FilterAndPatternSyntax.html) into a
CloudWatch metric, which is charged as a custom metric. Each value of a dimension is a metric of its
own, so leave out fields such as a request id or an IP address.

A subscription filter sends log events on as they arrive, to a Kinesis data stream, a Firehose stream,
a Lambda function or a CloudWatch Logs destination. A log group takes
[up to five](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/cloudwatch_limits_cwl.html).
The destination has to let CloudWatch Logs in: a stream through `role_arn`, a Lambda function through
a permission of its own.

### Masking

`data_protection_policy` finds sensitive data and masks it wherever log events are read, metric and
subscription filters included. Only an identity with `logs:Unmask` sees the original. Log events that
arrived before the policy are not masked. The policy has
[two statements](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/mask-sensitive-log-data-start.html)
with the same data identifiers: the complete example has both.

### Cost

Log data is charged by the GB when it is written, while it is stored and when it is queried. A data
protection policy is charged by the GB of log data it scans, at a rate that depends on the log class.
See [Amazon CloudWatch pricing](https://aws.amazon.com/cloudwatch/pricing/).

### Deleting a log group

`terraform destroy` deletes a log group with every log event in it.
`deletion_protection_enabled = true` makes AWS refuse, until it is set to false again.
`skip_destroy = true` takes the log group out of the state and leaves it in the account, but its
filters, its data protection policy and the streams named in `streams` are still deleted, the log
events of those streams included.

## Azure equivalent

| Azure | AWS | Notes |
|-------|-----|-------|
| Log Analytics workspace | Amazon CloudWatch Logs | There is no workspace to make: the log groups of a Region of an account sit side by side. |
| Table in a workspace | Log group | One for each application or service. Its log streams hold the log events of each source. |
| Table retention | Log group retention | `retention_in_days`, 90 days here and for ever when nobody sets it. |
| Diagnostic setting | None | Each service has a setting of its own that names the log group. Not in this module. |
| Data collection rule transformation that masks a column | CloudWatch Logs data protection policy | `data_protection_policy`. It finds the data by its kind, not by its column. |
| Data export rule | CloudWatch Logs subscription filter | `subscription_filters`. |
| Log search alert rule | CloudWatch Logs metric filter with a CloudWatch alarm | `metric_filters` makes the metric. The alarm is not in this module. |

Libre DevOps Azure module: [terraform-azurerm-log-analytics-workspace](https://github.com/libre-devops/terraform-azurerm-log-analytics-workspace).

## Usage

```hcl
module "logs" {
  source  = "libre-devops/cloudwatch-log-group/aws"
  version = "~> 6.0"

  tags = module.tags.tags

  log_groups = {
    "/ldo/prd/app" = {}
  }
}

# The log group's ARN is what the next module takes.
module "next" {
  source = "libre-devops/<module>/aws"

  log_group_arn = module.logs.arns["/ldo/prd/app"]
  tags          = module.tags.tags
}
```

What writes to a log group needs an IAM policy on
[the ARN with `:*` on the end](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/iam-identity-based-access-control-cwl.html),
which covers its streams:

```hcl
data "aws_iam_policy_document" "write_logs" {
  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = [module.logs.arns_with_wildcard["/ldo/prd/app"]]
  }
}
```

A log group kept for a year that sends every log event to a Lambda function:

```hcl
  log_groups = {
    "/ldo/prd/app" = {
      retention_in_days    = 365
      subscription_filters = { forward = { destination_arn = var.forwarder_function_arn } }
    }
  }
```

## Examples

- [`examples/minimal`](./examples/minimal) - one log group, required inputs only.
- [`examples/complete`](./examples/complete) - a log group with a key of your own, a metric that
  counts errors, a stream, and email addresses masked.

## Terraform policy

[`policies`](./policies) holds a [Terraform policy](https://developer.hashicorp.com/terraform/policy) for
the resources this module manages. In an HCP Terraform or Terraform Enterprise policy set it checks
every plan, whichever module or resource block a resource comes from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `logs_expire` | `aws_cloudwatch_log_group` | Set `retention_in_days` to a number of days and not to 0, so that log events expire. |

It warns and never stops a run, and the module works the same without it. To use it, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` if
it should stop a run. It needs Terraform 1.17 or later. `just policy` checks it with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
it is written.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-aws` action runs in CI). Install
just with `brew install just`, or `uv tool add rust-just` then `uv run just <recipe>`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just schema-coverage` (every provider argument and block exposed; needs uv), `just plan`,
`just apply`, `just destroy`, `just e2e`, `just test`, `just policy` (the Terraform policies and
their tests; needs tfpolicy), and `just docs` (the plan/apply/destroy
recipes mirror the action; `just e2e` applies an example then always destroys it, defaulting to
`minimal`, so nothing is left running). Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in the table
below so the reason is auditable.

| Trivy ID | Resource | Finding | Justification |
|----------|----------|---------|---------------|
| _None_   |          |         |               |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here. Both the file and this table are reviewed
in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.
