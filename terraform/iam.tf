resource "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
  # GitHub Actions presents this audience when requesting AWS credentials.
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1"]

  tags = local.common_tags
}

data "aws_iam_policy_document" "github_assume_role" {
  statement {
    sid     = "AllowGitHubActionsFromMain"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # Restricting the subject prevents forks, other repositories, and non-main
    # branches from assuming the production deployment role.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_owner}/${var.github_repo}:ref:refs/heads/main"]
    }
  }
}

resource "aws_iam_role" "github_deploy" {
  name               = var.github_deploy_role_name
  assume_role_policy = data.aws_iam_policy_document.github_assume_role.json
  tags               = local.common_tags
}

data "aws_iam_policy_document" "github_deploy" {
  statement {
    # ECR authorization tokens are account-level by AWS API design; repository
    # access is narrowed in the statements that perform image operations.
    sid       = "GetEcrAuthorizationToken"
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid    = "PushAndResolveSpecificRepository"
    effect = "Allow"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:CompleteLayerUpload",
      "ecr:DescribeImages",
      "ecr:DescribeRepositories",
      "ecr:InitiateLayerUpload",
      "ecr:PutImage",
      "ecr:UploadLayerPart"
    ]
    resources = [aws_ecr_repository.web.arn]
  }

  statement {
    sid    = "RunCommandOnDeploymentHost"
    effect = "Allow"
    actions = [
      "ssm:SendCommand"
    ]
    resources = [
      # The role can invoke only the stock shell document and this EC2 target.
      "arn:aws:ssm:${var.aws_region}:*:document/AWS-RunShellScript",
      aws_instance.app.arn
    ]
  }

  statement {
    # AWS does not support resource-level scoping for this polling API, so the
    # role gets read-only command status access instead of broader SSM actions.
    sid    = "ReadCommandStatus"
    effect = "Allow"
    actions = [
      "ssm:ListCommandInvocations"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "github_deploy" {
  name        = "${var.app_name}-github-deploy"
  description = "Least-privilege GitHub Actions permissions for building and deploying demo-app."
  policy      = data.aws_iam_policy_document.github_deploy.json
  tags        = local.common_tags
}

resource "aws_iam_role_policy_attachment" "github_deploy" {
  role       = aws_iam_role.github_deploy.name
  policy_arn = aws_iam_policy.github_deploy.arn
}

data "aws_iam_policy_document" "ec2_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "app_host" {
  name               = "${var.app_name}-ec2-runtime"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume_role.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy_attachment" "app_host_ssm" {
  role = aws_iam_role.app_host.name
  # Managed instance access is the replacement for SSH in this reference.
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

data "aws_iam_policy_document" "app_host_runtime" {
  statement {
    # The host needs a registry login to pull private images, but image write
    # permissions remain only with the CI/CD role.
    sid       = "GetEcrAuthorizationToken"
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid    = "PullFromSpecificRepository"
    effect = "Allow"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:DescribeImages"
    ]
    resources = [aws_ecr_repository.web.arn]
  }

  statement {
    sid    = "ReadApplicationRuntimeParameters"
    effect = "Allow"
    actions = [
      "ssm:GetParameter",
      "ssm:GetParameters",
      "ssm:GetParametersByPath"
    ]
    resources = [
      # Runtime config is intentionally scoped to one application prefix.
      "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter${local.ssm_prefix}/*"
    ]
  }
}

resource "aws_iam_policy" "app_host_runtime" {
  name        = "${var.app_name}-host-runtime"
  description = "Runtime permissions for the EC2 Docker Compose host."
  policy      = data.aws_iam_policy_document.app_host_runtime.json
  tags        = local.common_tags
}

resource "aws_iam_role_policy_attachment" "app_host_runtime" {
  role       = aws_iam_role.app_host.name
  policy_arn = aws_iam_policy.app_host_runtime.arn
}

resource "aws_iam_instance_profile" "app" {
  name = "${var.app_name}-ec2-profile"
  role = aws_iam_role.app_host.name
  tags = local.common_tags
}
