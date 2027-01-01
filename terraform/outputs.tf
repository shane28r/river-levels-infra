output "ecr_repository_urls" {
  description = "Where to push and pull each image, keyed by component."
  value       = { for name, repository in aws_ecr_repository.this : name => repository.repository_url }
}

output "github_images_role_arn" {
  description = "The role GitHub Actions uses to push images. The 12-digit number in it is the AWS account ID."
  value       = aws_iam_role.github_images.arn
}

output "server_id" {
  description = "The server's ID, used by make connect and make database."
  value       = aws_instance.server.id
}

output "site_url" {
  description = "The website's public address."
  value       = "https://${aws_cloudfront_distribution.website.domain_name}"
}
