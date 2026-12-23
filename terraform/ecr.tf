# One private image repository per deployable. An empty repository costs nothing.
locals {
  image_repositories = toset(["api", "client", "ingestor"])
}

resource "aws_ecr_repository" "this" {
  for_each = local.image_repositories

  name = "${var.project_name}/${each.key}"

  # A version tag always means the same build, so it can't be moved to another image.
  # Only "latest" (the newest build) and "stable" (the promoted one) can move.
  image_tag_mutability = "IMMUTABLE_WITH_EXCLUSION"

  # AWS calls these wildcards, but without a "*" each one matches that exact tag only.
  image_tag_mutability_exclusion_filter {
    filter      = "latest"
    filter_type = "WILDCARD"
  }

  image_tag_mutability_exclusion_filter {
    filter      = "stable"
    filter_type = "WILDCARD"
  }

  image_scanning_configuration {
    scan_on_push = true
  }
}

resource "aws_ecr_lifecycle_policy" "this" {
  for_each = aws_ecr_repository.this

  repository = each.value.name

  policy = jsonencode({
    rules = [
      {
        # Protects the "stable" image. ECR has no "keep" rule, but an image matched by
        # one rule can't be deleted by a later one. Only one image can be tagged
        # "stable", so there is never more than 1 and this rule deletes nothing.
        rulePriority = 1
        description  = "Protect the stable image"
        selection = {
          tagStatus      = "tagged"
          tagPatternList = ["stable"]
          countType      = "imageCountMoreThan"
          countNumber    = 1
        }
        action = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "Delete untagged images after 7 days"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 7
        }
        action = { type = "expire" }
      },
      {
        # Matches tagged images only. Counting "any" would also count the untagged
        # parts of multi-part images, so fewer than 30 builds would be kept.
        rulePriority = 3
        description  = "Keep the 30 newest tagged images"
        selection = {
          tagStatus      = "tagged"
          tagPatternList = ["*"]
          countType      = "imageCountMoreThan"
          countNumber    = 30
        }
        action = { type = "expire" }
      },
    ]
  })
}
