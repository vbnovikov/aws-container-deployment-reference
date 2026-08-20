#!/usr/bin/env bash
set -euo pipefail

fail() {
  echo "deploy-app.sh: $*" >&2
  exit 1
}

require_command() {
  local command_name="$1"
  command -v "${command_name}" >/dev/null 2>&1 || fail "${command_name} is required"
}

if [[ "${EUID}" -ne 0 ]]; then
  # Root ownership keeps release metadata and rendered secrets out of the
  # default unprivileged user boundary on the host.
  fail "must run as root because Docker, deployment files, and runtime env files are root-owned"
fi

require_command aws
require_command docker

app_root="${APP_ROOT:-/opt/demo-app}"
deploy_dir="${DEPLOY_DIR:-${app_root}/deploy}"
compose_file="${COMPOSE_FILE:-${deploy_dir}/compose.yml}"
render_env_script="${RENDER_ENV_SCRIPT:-${deploy_dir}/render-env.sh}"
runtime_env_file="${RUNTIME_ENV_FILE:-${app_root}/runtime.env}"
release_env_file="${RELEASE_ENV_FILE:-${app_root}/release.env}"
aws_region="${AWS_REGION:-ca-central-1}"
aws_account_id="${AWS_ACCOUNT_ID:-123456789012}"
ecr_repository="${ECR_REPOSITORY:-demo-app/web}"
ssm_prefix="${SSM_PREFIX:-/demo/production/app/}"
caddy_domain="${CADDY_DOMAIN:-app.example.com}"
health_timeout_seconds="${HEALTH_TIMEOUT_SECONDS:-180}"

image_ref="${1:-${APP_IMAGE:-}}"

[[ -n "${image_ref}" ]] || fail "image reference is required"
[[ -f "${compose_file}" ]] || fail "missing compose file at ${compose_file}"
[[ -x "${render_env_script}" ]] || fail "missing executable render script at ${render_env_script}"

if [[ "${image_ref}" =~ [[:space:]] ]]; then
  # Reject whitespace and newlines before the value is written into env files or
  # passed to Docker commands.
  fail "image reference must not contain whitespace"
fi

if [[ ! "${image_ref}" =~ ^[0-9]{12}\.dkr\.ecr\.[a-z0-9-]+\.amazonaws\.com/[A-Za-z0-9][A-Za-z0-9._/-]*@sha256:[a-f0-9]{64}$ ]]; then
  # Tags are mutable release names; this host accepts only immutable manifests.
  fail "image reference must be a digest-pinned ECR reference"
fi

expected_prefix="${aws_account_id}.dkr.ecr.${aws_region}.amazonaws.com/${ecr_repository}@sha256:"
if [[ "${image_ref}" != "${expected_prefix}"* ]]; then
  # Prevent a compromised or misconfigured workflow from pointing this host at
  # an unexpected account, region, or repository.
  fail "image reference must target ${aws_account_id}.dkr.ecr.${aws_region}.amazonaws.com/${ecr_repository}"
fi

if [[ "${caddy_domain}" =~ [[:space:]] ]]; then
  fail "CADDY_DOMAIN must not contain whitespace"
fi

write_release_env() {
  local tmp_file

  tmp_file="$(mktemp "${release_env_file}.XXXXXX")"
  {
    echo "APP_IMAGE=${image_ref}"
    echo "RUNTIME_ENV_FILE=${runtime_env_file}"
    echo "CADDY_DOMAIN=${caddy_domain}"
  } > "${tmp_file}"

  # Atomic replacement avoids Compose reading a partially written release file.
  chown root:root "${tmp_file}"
  chmod 0640 "${tmp_file}"
  mv "${tmp_file}" "${release_env_file}"
}

wait_for_health() {
  local deadline
  local container_id
  local status

  deadline=$((SECONDS + health_timeout_seconds))

  while (( SECONDS < deadline )); do
    container_id="$(docker compose --env-file "${release_env_file}" -f "${compose_file}" ps -q app || true)"

    if [[ -n "${container_id}" ]]; then
      status="$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "${container_id}" 2>/dev/null || true)"

      if [[ "${status}" == "healthy" ]]; then
        echo "Application container is healthy"
        return 0
      fi

      if [[ "${status}" == "unhealthy" || "${status}" == "exited" || "${status}" == "dead" ]]; then
        # Stop early on terminal failures so logs point to the first bad release
        # attempt instead of waiting for the full timeout.
        break
      fi
    fi

    sleep 5
  done

  docker compose --env-file "${release_env_file}" -f "${compose_file}" ps || true
  docker compose --env-file "${release_env_file}" -f "${compose_file}" logs --tail=80 app || true
  fail "application did not become healthy within ${health_timeout_seconds} seconds"
}

install -d -m 0755 -o root -g root "${app_root}" "${deploy_dir}"

AWS_REGION="${aws_region}" SSM_PREFIX="${ssm_prefix}" "${render_env_script}" "${runtime_env_file}"
write_release_env

registry="${image_ref%%/*}"
# The instance role supplies the ECR password at deploy time; no registry secret
# is stored on disk or in the GitHub workflow.
aws ecr get-login-password --region "${aws_region}" \
  | docker login --username AWS --password-stdin "${registry}" >/dev/null

# Validate the fully rendered Compose model before pulling or replacing the
# running service.
docker compose --env-file "${release_env_file}" -f "${compose_file}" config >/dev/null
docker compose --env-file "${release_env_file}" -f "${compose_file}" pull
docker compose --env-file "${release_env_file}" -f "${compose_file}" up -d --remove-orphans

wait_for_health

echo "Deployed ${image_ref}"
