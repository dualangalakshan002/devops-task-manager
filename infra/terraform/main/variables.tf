variable "aws_region" {
  description = "AWS region, the account SCP only allows Sydney"
  type        = string
  default     = "ap-southeast-2"
}

variable "instance_type" {
  description = "EC2 size, t3.small gives 2 GB RAM for nginx, 3 api replicas and postgres"
  type        = string
  default     = "t3.small"
}

variable "github_repo" {
  description = "GitHub repository allowed to deploy, in owner/name form"
  type        = string
  default     = "dualangalakshan002/devops-task-manager"
}