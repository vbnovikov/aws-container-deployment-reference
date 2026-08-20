# AWS Container Deployment Reference

A reference architecture for deploying a containerized web application to AWS using GitHub OIDC, immutable ECR images, Systems Manager, Docker Compose, and runtime secrets from Parameter Store.

This repository is intentionally compact. It shows a production-shaped pattern for a single EC2 deployment host without turning the example into a full platform.

## What This Demonstrates

- GitHub Actions deployment without long-lived AWS credentials.
- GitHub OIDC trust scoped to one repository and the `main` branch.
- ECR image publishing with immutable tags, scan-on-push, and digest-pinned releases.
- SSM Run Command deployment with no SSH access path.
- Runtime configuration loaded from SSM Parameter Store on the host.
- Docker Compose service orchestration behind Caddy.
- Health-gated deployment so a bad container does not silently become the active release.
- IAM policies scoped to the repository, instance, ECR repository, and parameter prefix used by the application.

## Architecture

```mermaid
flowchart TD
  developer[Developer] --> github[GitHub repository]
  github --> actions[GitHub Actions]
  actions -->|OIDC token| iam[AWS IAM role]
  iam --> ecr[Amazon ECR]
  actions -->|build and push SHA tag| ecr
  actions -->|resolve sha256 digest| ecr
  actions -->|SSM Run Command| ssm[AWS Systems Manager]
  ssm --> ec2[EC2 host: demo-app-prod]
  ec2 --> compose[Docker Compose]
  compose --> caddy[Caddy reverse proxy]
  caddy --> app[demo-app container]
  app --> health[GET /health]
  ssm_params[SSM Parameter Store] --> render[render-env.sh]
  render --> runtime_env[root-owned runtime env file]
  runtime_env --> compose
```

The public endpoint is `https://app.example.com`. Caddy terminates TLS and proxies to the demo app over the local Compose network. The app container is not directly exposed on the host.

## Deployment Flow

1. A deployment is manually started from the `main` branch.
2. GitHub Actions requests an OIDC token for the workflow run.
3. AWS STS exchanges that token for the `demo-app-github-deploy` role.
4. The workflow logs in to ECR and checks whether an image tagged with the current Git SHA already exists.
5. If missing, the workflow builds `app/Dockerfile` and pushes `demo-app/web:<git-sha>`.
6. The workflow resolves that tag to an immutable digest such as `sha256:...`.
7. The workflow constructs a digest-pinned image reference:

   ```text
   123456789012.dkr.ecr.ca-central-1.amazonaws.com/demo-app/web@sha256:...
   ```

8. GitHub Actions sends the deployment bundle and image reference to the EC2 host through SSM Run Command.
9. The host renders runtime configuration from `/demo/production/app/`, writes a root-owned env file, pulls the digest-pinned image, and runs Docker Compose.
10. The deployment waits for the app container health check before reporting success.

## Security Decisions

GitHub OIDC is used instead of long-lived AWS access keys. The workflow receives short-lived AWS credentials only after AWS validates the repository, branch, and intended audience in the OIDC token.

Production deployment uses immutable image digests. A mutable tag can move after review; a digest identifies the exact image manifest that was deployed.

SSM Run Command is used instead of SSH. The instance has no inbound port 22 rule, no deploy key distribution, and no bastion requirement. AWS records the command path through IAM and SSM.

Runtime secrets do not live in GitHub Actions and are not embedded into the image. The image is built once, and the EC2 host renders environment values from SSM Parameter Store at deployment time.

IAM is scoped narrowly. The GitHub role can push and resolve one ECR repository and invoke SSM on the deployment host. The EC2 role can pull from that repository and read only the application parameter prefix.

There is no inbound SSH rule. The security group allows HTTP and HTTPS for Caddy, while management access flows through the SSM control plane.

## Repository Structure

```text
.
├── architecture/        Detailed architecture notes and trust boundaries
├── app/                 Minimal Node.js service with / and /health
├── deploy/              Host-side Compose, Caddy, and deployment scripts
├── scripts/             CI helper scripts
├── terraform/           ECR, IAM, EC2, SSM, and provider configuration
└── .github/workflows/   GitHub Actions deployment workflow
```

## Setup

1. Replace the placeholder values with values for your AWS account and GitHub repository:

   - AWS account ID: `123456789012`
   - AWS region: `ca-central-1`
   - App name: `demo-app`
   - Domain: `app.example.com`
   - ECR repository: `demo-app/web`
   - SSM prefix: `/demo/production/app/`
   - IAM role: `demo-app-github-deploy`
   - EC2 instance tag: `demo-app-prod`

2. Create or choose a VPC and public subnet for the EC2 host.

3. Provision infrastructure:

   ```bash
   cd terraform
   terraform init
   terraform plan \
     -var 'github_owner=your-github-username' \
     -var 'vpc_id=vpc-xxxxxxxxxxxxxxxxx' \
     -var 'subnet_id=subnet-xxxxxxxxxxxxxxxxx'
   terraform apply \
     -var 'github_owner=your-github-username' \
     -var 'vpc_id=vpc-xxxxxxxxxxxxxxxxx' \
     -var 'subnet_id=subnet-xxxxxxxxxxxxxxxxx'
   ```

   If your AWS account already has the GitHub OIDC provider, import or reuse that provider rather than creating a duplicate.

4. Store runtime configuration in SSM Parameter Store:

   ```bash
   aws ssm put-parameter --name /demo/production/app/database-url --type SecureString --value 'replace-me' --overwrite
   aws ssm put-parameter --name /demo/production/app/api-key --type SecureString --value 'replace-me' --overwrite
   aws ssm put-parameter --name /demo/production/app/app-env --type String --value production --overwrite
   ```

5. Point DNS for `app.example.com` to the EC2 host. Caddy can then request and renew public TLS certificates automatically.

6. Update `.github/workflows/deploy.yml` if you changed the account ID, region, domain, role name, repository name, or instance tag.

## Deployment

Deployments run manually:

1. Push to `main`.
2. Open the GitHub Actions `Deploy` workflow.
3. Select `Run workflow`.
4. Confirm the workflow builds or reuses the current Git SHA image, resolves the digest, and sends the SSM deployment command.

The host-side script rejects tag-only image references and malformed values. A deployment is considered successful only after Docker Compose reports a healthy app container.

## Rollback Strategy

ECR keeps a limited set of recent images. To roll back, choose a previously deployed digest from workflow logs, ECR image details, or release records, then invoke the same SSM deployment command with that digest-pinned image reference.

The rollback path should use the same host script because it preserves the same validation, environment rendering, Docker pull, Compose update, and health check behavior as a forward deployment.

## Failure Modes

ECR image missing: the workflow builds the current Git SHA image if the tag is absent. If the repository is missing or credentials are wrong, the build or push fails before deployment.

Digest resolution failure: the workflow stops if it cannot resolve a valid `sha256` digest. It never deploys a mutable tag as a fallback.

SSM command failure: the workflow polls SSM command status and fails if the command is cancelled, times out, or exits unsuccessfully.

Missing parameter: `render-env.sh` exits before Compose is updated if a required SSM parameter is absent or unreadable.

Bad container image: Compose may pull the image, but the deployment fails unless the app health check returns success.

Reverse proxy routing failure: the app container can be healthy while external routing is wrong. In production, add external synthetic checks for the Caddy endpoint and TLS path.

## Production Considerations

A larger production environment might add autoscaling, an Application Load Balancer, multiple availability zones, ECS or EKS, centralized logs, metrics and alerts, secret rotation, deployment approvals, and blue/green or canary releases.

This reference keeps EC2 and Docker Compose intentionally because it makes the deployment mechanics easy to inspect: identity, image immutability, SSM control, runtime configuration, and health-gated rollout are visible in a small repository.

## Background

This repository is a sanitized reference implementation derived from deployment patterns I have used while operating production SaaS infrastructure. It contains no proprietary application code, production credentials, customer information, or private infrastructure identifiers.
