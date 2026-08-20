data "aws_ami" "amazon_linux_2023" {
  # A current vendor AMI keeps the example runnable; production teams often pin
  # an approved image ID through var.ami_id for change control.
  count       = var.ami_id == null ? 1 : 0
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_security_group" "app" {
  name        = "${var.app_name}-web"
  description = "Allow HTTP and HTTPS to Caddy; no inbound SSH."
  vpc_id      = var.vpc_id

  ingress {
    description = "HTTP for Caddy automatic HTTPS challenge and redirect"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = var.allowed_http_cidrs
  }

  ingress {
    description = "HTTPS to Caddy"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = var.allowed_http_cidrs
  }

  egress {
    # The host pulls images and talks to AWS control-plane APIs. Lock this down
    # further with VPC endpoints or egress filtering in stricter environments.
    description = "Outbound access for ECR, SSM, package installation, and TLS"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, {
    Name = "${var.app_name}-web"
  })
}

resource "aws_instance" "app" {
  ami                         = var.ami_id != null ? var.ami_id : data.aws_ami.amazon_linux_2023[0].id
  instance_type               = var.instance_type
  subnet_id                   = var.subnet_id
  vpc_security_group_ids      = [aws_security_group.app.id]
  iam_instance_profile        = aws_iam_instance_profile.app.name
  associate_public_ip_address = true

  metadata_options {
    # IMDSv2 protects instance credentials from common SSRF-style metadata
    # access patterns.
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  user_data = <<-USERDATA
    #!/bin/bash
    set -euxo pipefail

    dnf update -y
    dnf install -y amazon-ssm-agent awscli curl docker

    systemctl enable --now amazon-ssm-agent
    systemctl enable --now docker

    # Deployment artifacts are root-owned because SSM commands run with host
    # privileges and render runtime secrets under this tree.
    install -d -m 0755 -o root -g root /opt/demo-app
    install -d -m 0755 -o root -g root /opt/demo-app/deploy
    install -d -m 0755 -o root -g root /opt/demo-app/releases

    if ! docker compose version >/dev/null 2>&1; then
      # Amazon Linux package availability varies by AMI date; installing the
      # Compose plugin here keeps the host bootstrap explicit for the reference.
      install -d -m 0755 /usr/local/lib/docker/cli-plugins
      curl -fsSL \
        "https://github.com/docker/compose/releases/download/v2.29.7/docker-compose-linux-x86_64" \
        -o /usr/local/lib/docker/cli-plugins/docker-compose
      chmod 0755 /usr/local/lib/docker/cli-plugins/docker-compose
    fi
  USERDATA

  tags = merge(local.common_tags, {
    Name   = var.instance_name
    Domain = var.domain_name
  })
}
