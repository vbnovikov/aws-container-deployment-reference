output "ecr_repository_url" {
  description = "ECR repository URL for the demo web image."
  value       = aws_ecr_repository.web.repository_url
}

output "github_actions_role_arn" {
  description = "IAM role ARN configured for GitHub Actions OIDC."
  value       = aws_iam_role.github_deploy.arn
}

output "deployment_instance_name" {
  description = "EC2 instance Name tag used by the SSM deployment command."
  value       = var.instance_name
}

output "ssm_parameter_prefix" {
  description = "Runtime configuration prefix read by render-env.sh."
  value       = "${local.ssm_prefix}/"
}
