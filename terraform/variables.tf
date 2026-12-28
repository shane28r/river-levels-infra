variable "aws_region" {
  description = "AWS region to deploy into."
  type        = string
  default     = "eu-west-2"
}

variable "project_name" {
  description = "Project name, used to tag resources."
  type        = string
  default     = "river-levels"
}

variable "archive_bucket" {
  description = "The S3 bucket holding the archive of daily readings. Set it in terraform.tfvars, which isn't committed."
  type        = string
}

variable "server_type" {
  description = "Size of the server. It must be an ARM type, such as t4g.small or t4g.medium."
  type        = string
  default     = "t4g.small"
}

variable "data_disk_gb" {
  description = "Size of the database's disk in GB. It can go up later, but never down."
  type        = number
  default     = 80
}
