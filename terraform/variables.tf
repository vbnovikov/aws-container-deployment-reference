variable "aws_region" {
  description = "AWS region for the deployment reference."
  type        = string
  default     = "ca-central-1"
}

variable "app_name" {
  description = "Application name used for resource names and tags."
  type        = string
  default     = "demo-app"
}

variable "environment" {
  description = "Deployment environment label."
  type        = string
  default     = "production"
}

variable "domain_name" {
  description = "Public domain served by Caddy."
  type        = string
  default     = "app.example.com"
}

variable "github_owner" {
  description = "GitHub organization or username that owns the repository."
  type        = string
  default     = "your-github-username"
}

variable "github_repo" {
  description = "GitHub repository allowed to assume the deployment role."
  type        = string
  default     = "aws-container-deployment-reference"
}

variable "github_deploy_role_name" {
  description = "IAM role name assumed by GitHub Actions through OIDC."
  type        = string
  default     = "demo-app-github-deploy"
}

variable "instance_name" {
  description = "Name tag used to target the EC2 host through SSM Run Command."
  type        = string
  default     = "demo-app-prod"
}

variable "ssm_parameter_prefix" {
  description = "SSM Parameter Store prefix for runtime configuration."
  type        = string
  default     = "/demo/production/app/"

  validation {
    # Absolute paths prevent accidental reads from a caller-relative namespace.
    condition     = startswith(var.ssm_parameter_prefix, "/")
    error_message = "ssm_parameter_prefix must begin with a slash."
  }
}

variable "vpc_id" {
  description = "Existing VPC ID for the deployment host."
  type        = string
}

variable "subnet_id" {
  description = "Existing public subnet ID for the deployment host."
  type        = string
}

variable "allowed_http_cidrs" {
  description = "CIDR ranges allowed to reach HTTP and HTTPS on the reverse proxy."
  type        = list(string)
  # Public ingress is acceptable for this internet-facing example; restrict this
  # list when fronting the host with a CDN, VPN, or corporate allowlist.
  default = ["0.0.0.0/0"]
}

variable "instance_type" {
  description = "EC2 instance type for the Docker Compose host."
  type        = string
  default     = "t3.micro"
}

variable "ami_id" {
  description = "Optional AMI override. Defaults to the latest Amazon Linux 2023 AMI."
  type        = string
  default     = null
}
