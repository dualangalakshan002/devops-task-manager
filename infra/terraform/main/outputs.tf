output "instance_id" {
  value = aws_instance.server.id
}

output "public_ip" {
  value = aws_instance.server.public_ip
}

output "public_dns" {
  value = aws_instance.server.public_dns
}

output "github_deploy_role_arn" {
  value     = aws_iam_role.github_deploy.arn
  sensitive = true
}