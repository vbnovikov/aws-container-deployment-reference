terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# Used when constructing account-scoped ARNs; avoiding a hard-coded account ID
# keeps the Terraform reusable while docs and workflow show sanitized examples.
data "aws_caller_identity" "current" {}

locals {
  ecr_repository_name = "${var.app_name}/web"
  # Normalize the prefix once so IAM policy ARNs and host scripts agree on the
  # exact Parameter Store namespace.
  ssm_prefix = trimsuffix(var.ssm_parameter_prefix, "/")

  common_tags = {
    Application = var.app_name
    Environment = var.environment
    ManagedBy   = "terraform"
    Repository  = var.github_repo
  }
}
