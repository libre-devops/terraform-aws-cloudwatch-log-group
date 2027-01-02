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
