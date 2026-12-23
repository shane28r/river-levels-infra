output "ecr_repository_urls" {
  description = "Where to push and pull each image, keyed by component."
  value       = { for name, repository in aws_ecr_repository.this : name => repository.repository_url }
}
