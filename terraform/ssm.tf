# These placeholder values make the reference architecture applyable without
# committing real secrets. In a production account, rotate these values outside
# Git and avoid committing Terraform state.
resource "aws_ssm_parameter" "database_url" {
  name  = "${local.ssm_prefix}/database-url"
  type  = "SecureString"
  value = "replace-me"

  lifecycle {
    # Terraform establishes the parameter name and IAM surface, while operators
    # can rotate the secret value without fighting future applies.
    ignore_changes = [value]
  }

  tags = local.common_tags
}

resource "aws_ssm_parameter" "api_key" {
  name  = "${local.ssm_prefix}/api-key"
  type  = "SecureString"
  value = "replace-me"

  lifecycle {
    # Keep placeholder values out of drift correction; real values are managed
    # through an operational secret rotation path.
    ignore_changes = [value]
  }

  tags = local.common_tags
}

resource "aws_ssm_parameter" "app_env" {
  name  = "${local.ssm_prefix}/app-env"
  type  = "String"
  value = var.environment

  tags = local.common_tags
}
