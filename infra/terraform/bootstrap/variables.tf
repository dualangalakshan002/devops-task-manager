variable "aws_region" {
  description = "AWS region, the account SCP only allows Sydney"
  type        = string
  default     = "ap-southeast-2"
}

variable "state_bucket_name" {
  description = "Globally unique name for the Terraform state bucket"
  type        = string
  default     = "taskmanager-tfstate-dualangalakshan002"
}