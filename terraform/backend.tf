# The bucket and region are supplied at init time from backend.hcl, which is not
# committed. Copy backend.hcl.example to get started.
terraform {
  backend "s3" {
    key          = "river-levels/terraform.tfstate"
    encrypt      = true
    use_lockfile = true # Locks state in S3 itself, so no DynamoDB table is needed.
  }
}
