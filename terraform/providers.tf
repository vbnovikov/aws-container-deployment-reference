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

data "aws_caller_identity" "current" {}

locals {
  ecr_repository_name = "${var.app_name}/web"
  ssm_prefix          = trimsuffix(var.ssm_parameter_prefix, "/")

  common_tags = {
    Application = var.app_name
    Environment = var.environment
    ManagedBy   = "terraform"
    Repository  = var.github_repo
  }
}
