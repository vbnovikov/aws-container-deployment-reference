# Architecture Notes

This document expands on the deployment boundaries in the reference implementation. The design is small on purpose: one GitHub repository, one ECR repository, one deployment role, one EC2 host, one Docker Compose project, and one SSM Parameter Store prefix.

## Trust Boundaries

```mermaid
flowchart LR
  subgraph github_boundary[GitHub boundary]
    repo[Repository]
    workflow[GitHub Actions workflow]
  end

  subgraph aws_control[AWS control plane]
    oidc[OIDC provider]
    role[IAM deployment role]
    ecr[ECR repository]
    ssm[Systems Manager]
    params[Parameter Store]
  end

  subgraph host_boundary[EC2 host boundary]
    agent[SSM agent]
    render[render-env.sh]
    compose[Docker Compose]
    caddy[Caddy]
    app[demo-app]
  end

  repo --> workflow
  workflow -->|OIDC token| oidc
  oidc --> role
  role --> ecr
  role --> ssm
  ssm --> agent
  agent --> render
  params --> render
  render --> compose
  ecr --> compose
  compose --> caddy
  caddy --> app
```

The key boundary is between CI/CD and runtime. GitHub Actions can build images and trigger deployment, but it does not hold runtime secrets. The EC2 instance can read runtime parameters, but it does not need permission to push images.

## CI/CD Boundary

The GitHub Actions workflow uses:

```yaml
permissions:
  contents: read
  id-token: write
```

`contents: read` allows checkout. `id-token: write` allows the runner to request an OIDC token. The IAM trust policy validates both the token audience and the exact repository branch subject:

```text
repo:your-github-username/aws-container-deployment-reference:ref:refs/heads/main
```

This keeps deployment authority tied to the intended repository and branch instead of any workflow that can reach the AWS account.

## AWS Identity Flow

1. GitHub Actions requests an OIDC token for the workflow run.
2. AWS STS validates the token against `token.actions.githubusercontent.com`.
3. STS returns short-lived credentials for `demo-app-github-deploy`.
4. The workflow uses those credentials to push to ECR, resolve image metadata, and call SSM Run Command.

No static AWS keys are stored in the repository or workflow configuration.

## Deployment Control Plane

SSM Run Command is the deployment control plane. The workflow packages the Compose file, Caddyfile, and host scripts into the SSM command payload. The host writes those files under `/opt/demo-app/deploy` and then runs `deploy-app.sh` with the digest-pinned image reference.

This keeps the host reachable for deployment without opening SSH. Operators can inspect command history through SSM and CloudTrail.

## Runtime Configuration Boundary

Runtime configuration is pulled by the EC2 host from SSM Parameter Store:

```text
/demo/production/app/database-url
/demo/production/app/api-key
/demo/production/app/app-env
```

`render-env.sh` writes a root-owned env file with `0600` permissions. Docker Compose reads the file during container creation. The values are not present in the GitHub workflow, the Docker build context, or the container image layers.

## Network Exposure

The security group allows inbound HTTP and HTTPS only. Port 22 is intentionally absent. Caddy receives public traffic and proxies to `app:3000` on the internal Compose network.

The app service uses `expose` instead of a host port mapping. This allows Caddy to reach the service without publishing the app container directly on the EC2 host.

## Image Immutability

The workflow tags images with the Git SHA, then resolves that tag to the ECR manifest digest. The deployment script accepts only references shaped like:

```text
123456789012.dkr.ecr.ca-central-1.amazonaws.com/demo-app/web@sha256:...
```

The host never deploys a mutable `:tag` reference. This prevents a release from changing after review because the digest identifies the exact image manifest.

## Least Privilege Shape

The GitHub deployment role is scoped to:

- ECR authorization and write/read actions for `demo-app/web`.
- SSM Run Command for the deployment host.
- SSM command status reads needed by the workflow.

The EC2 runtime role is scoped to:

- SSM managed instance access.
- ECR authorization and read actions for `demo-app/web`.
- SSM parameter reads under `/demo/production/app/`.

This is still a reference implementation, so each production account should review actions against its own logging, encryption, and organizational guardrail requirements.
