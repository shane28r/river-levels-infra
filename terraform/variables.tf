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
