# river-levels-infra

Terraform for hosting the [river levels API](https://github.com/shane28r/river-levels-api) on AWS.

This is the project skeleton: it sets up the provider, remote state and checks, and doesn't create any AWS resources yet.

## Layout

| Path | Purpose |
| --- | --- |
| `terraform/versions.tf` | Terraform and provider versions |
| `terraform/providers.tf` | AWS provider and default tags |
| `terraform/backend.tf` | Remote state in S3 |
| `terraform/variables.tf` | Input variables |
| `.github/workflows/ci.yml` | Runs `make check` on every push and pull request |

## Setup

Install Terraform 1.17 or a later 1.x release:

```bash
brew tap hashicorp/tap
brew install hashicorp/tap/terraform
```

Then run the checks, which need no AWS account or credentials:

```bash
make check
```

## Connecting to AWS

Remote state needs an existing private S3 bucket with versioning turned on. This project doesn't create that bucket.

1. Copy `terraform/backend.hcl.example` to `terraform/backend.hcl` and fill in the bucket name.
2. Choose your AWS credentials, for example with `export AWS_PROFILE=<profile>`.
3. Run `make init`, then `make plan` to see what would change.

## What stays out of Git

State, saved plans, `*.tfvars`, `backend.hcl` and keys are all ignored. `.terraform.lock.hcl` is committed so that every machine uses the same provider builds.
