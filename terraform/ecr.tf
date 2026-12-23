# One private image repository per deployable. An empty repository costs nothing.
locals {
  image_repositories = toset(["api", "client", "ingestor"])
}

resource "aws_ecr_repository" "this" {
  for_each = local.image_repositories

  name = "${var.project_name}/${each.key}"

  # A tag always means the same build, so tag images with the Git commit, not "latest".
  image_tag_mutability = "IMMUTABLE"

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
        rulePriority = 1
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
        # parts of multi-part images, so fewer than 10 builds would be kept.
        rulePriority = 2
        description  = "Keep the 10 newest tagged images"
        selection = {
          tagStatus      = "tagged"
          tagPatternList = ["*"]
          countType      = "imageCountMoreThan"
          countNumber    = 10
        }
        action = { type = "expire" }
      },
    ]
  })
}
