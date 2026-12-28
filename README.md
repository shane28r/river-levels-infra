# river-levels-infra

Terraform for hosting the [river levels API](https://github.com/shane28r/river-levels-api) on AWS.

So far it creates:

- The ECR repositories that hold the Docker images: `river-levels/api`, `river-levels/client` and `river-levels/ingestor`. Each one keeps its 30 newest tagged images, and never deletes the one tagged `stable`. Only the `latest` and `stable` tags can move from one image to another.
- A role that lets GitHub Actions push images to them, without an AWS key stored in GitHub.

## Layout

| Path | Purpose |
| --- | --- |
| `terraform/versions.tf` | Terraform and provider versions |
| `terraform/providers.tf` | AWS provider and default tags |
| `terraform/backend.tf` | Remote state in S3 |
| `terraform/ecr.tf` | Docker image repositories and their clean-up rules |
| `terraform/github.tf` | The GitHub login, and the role that pushes images |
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

## How GitHub pushes images

When a workflow runs, GitHub can give it a signed token saying which repository and branch it is running from. AWS checks that token and hands back a temporary login for the `river-levels-github-images` role. This is called OIDC. The role can push and read images in the three repositories above, and nothing else.

Only the `main` branches of `river-levels-api` and `river-levels-client` can use the role. To let another repository in, add a line to `github_image_publishers` in `terraform/github.tf`.

Each of those repositories needs the AWS account ID to find the role. After applying this project:

1. Run `terraform -chdir=terraform output github_images_role_arn`. The account ID is the 12-digit number in the result.
2. In each repository on GitHub, open **Settings → Secrets and variables → Actions** and choose **New repository secret**.
3. Name it `AWS_ACCOUNT_ID`, and paste in the 12 digits.

## What stays out of Git

State, saved plans, `*.tfvars`, `backend.hcl` and keys are all ignored. `.terraform.lock.hcl` is committed so that every machine uses the same provider builds.
