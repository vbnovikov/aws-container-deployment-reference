#!/usr/bin/env bash
set -euo pipefail

fail() {
  echo "render-env.sh: $*" >&2
  exit 1
}

if [[ "${EUID}" -ne 0 ]]; then
  fail "must run as root so the rendered env file can be root-readable only"
fi

command -v aws >/dev/null 2>&1 || fail "aws CLI is required"

output_file="${1:-/opt/demo-app/runtime.env}"
aws_region="${AWS_REGION:-ca-central-1}"
ssm_prefix="${SSM_PREFIX:-/demo/production/app/}"

if [[ "${ssm_prefix}" != /* ]]; then
  fail "SSM_PREFIX must start with /"
fi

if [[ "${ssm_prefix}" != */ ]]; then
  ssm_prefix="${ssm_prefix}/"
fi

fetch_parameter() {
  local parameter_name="$1"

  aws ssm get-parameter \
    --name "${ssm_prefix}${parameter_name}" \
    --with-decryption \
    --region "${aws_region}" \
    --query "Parameter.Value" \
    --output text
}

write_env_value() {
  local key="$1"
  local value="$2"
  local escaped

  if [[ ! "${key}" =~ ^[A-Z_][A-Z0-9_]*$ ]]; then
    fail "invalid env key ${key}"
  fi

  escaped="${value//\\/\\\\}"
  escaped="${escaped//\"/\\\"}"
  escaped="${escaped//$'\n'/\\n}"

  printf '%s="%s"\n' "${key}" "${escaped}"
}

database_url="$(fetch_parameter "database-url")"
api_key="$(fetch_parameter "api-key")"
app_env="$(fetch_parameter "app-env")"

output_dir="$(dirname "${output_file}")"
install -d -m 0750 -o root -g root "${output_dir}"

tmp_file="$(mktemp "${output_file}.XXXXXX")"
trap 'rm -f "${tmp_file}"' EXIT

{
  echo "# Generated from AWS SSM Parameter Store."
  echo "# Do not commit this file or bake it into a container image."
  write_env_value "DATABASE_URL" "${database_url}"
  write_env_value "API_KEY" "${api_key}"
  write_env_value "APP_ENV" "${app_env}"
} > "${tmp_file}"

chown root:root "${tmp_file}"
chmod 0600 "${tmp_file}"
mv "${tmp_file}" "${output_file}"
trap - EXIT

echo "Rendered runtime environment to ${output_file}"
