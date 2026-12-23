# river-levels-infra

Terraform for hosting the [river levels API](https://github.com/shane28r/river-levels-api) on AWS.

So far it creates the ECR repositories that hold the Docker images: `river-levels/api`, `river-levels/client` and `river-levels/ingestor`. Each one keeps its 10 newest tagged images.

## Layout

| Path | Purpose |
| --- | --- |
| `terraform/versions.tf` | Terraform and provider versions |
| `terraform/providers.tf` | AWS provider and default tags |
| `terraform/backend.tf` | Remote state in S3 |
| `terraform/ecr.tf` | Docker image repositories and their clean-up rules |
| `terraform/variables.tf` | Input variables |
| `terraform/outputs.tf` | Values other tools need, such as image repository URLs |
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
