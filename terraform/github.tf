# Lets GitHub Actions push Docker images without an AWS key being stored in GitHub.
# GitHub gives each workflow run a signed token saying which repository and branch it
# is running from. AWS checks the token and hands back a login that expires by itself.

locals {
  # Which GitHub repositories and branches may log in, matched exactly.
  # The numbers are GitHub's permanent IDs for the owner and the repository. GitHub
  # includes them for repositories created after 15 July 2026, so that someone who
  # later took over the name couldn't log in. They are public, not secret.
  github_image_publishers = [
    "repo:shane28r@36576001/river-levels-api@1500442231:ref:refs/heads/main",
    "repo:shane28r@36576001/river-levels-client@1502134368:ref:refs/heads/main",
  ]
}

# Tells AWS to accept tokens signed by GitHub. An AWS account can only have one of these
# for GitHub, so other projects in the account would share it.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

# Who may use the role: only the repositories and branches listed above.
data "aws_iam_policy_document" "github_images_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    # Who the token is for.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # Who is asking.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.github_image_publishers
    }
  }
}

# The temporary identity GitHub takes on. The API's and client's workflows refer to it by name.
resource "aws_iam_role" "github_images" {
  name               = "${var.project_name}-github-images"
  description        = "Used by GitHub Actions to push Docker images to ECR"
  assume_role_policy = data.aws_iam_policy_document.github_images_trust.json
}

# What the role may do: push and read images, but not delete them or change settings.
data "aws_iam_policy_document" "github_images" {
  # Needed for docker login. AWS doesn't allow this one to be limited to a repository.
  statement {
    sid       = "LogInToEcr"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "PushAndReadImages"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:CompleteLayerUpload",
      "ecr:DescribeImages",
      "ecr:InitiateLayerUpload",
      "ecr:PutImage",
      "ecr:UploadLayerPart",
    ]
    resources = [for repository in aws_ecr_repository.this : repository.arn]
  }
}

resource "aws_iam_role_policy" "github_images" {
  name   = "push-images"
  role   = aws_iam_role.github_images.id
  policy = data.aws_iam_policy_document.github_images.json
}
