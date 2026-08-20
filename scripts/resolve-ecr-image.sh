#!/usr/bin/env bash
set -euo pipefail

fail() {
  echo "resolve-ecr-image.sh: $*" >&2
  exit 1
}

repository_name="${1:-}"
image_tag="${2:-}"
aws_region="${AWS_REGION:-ca-central-1}"

[[ -n "${repository_name}" ]] || fail "repository name is required"
[[ -n "${image_tag}" ]] || fail "image tag is required"

if [[ "${repository_name}" =~ [[:space:]] || "${image_tag}" =~ [[:space:]] ]]; then
  # These values become AWS CLI arguments and deployment metadata, so fail fast
  # on newline or whitespace injection.
  fail "repository name and image tag must not contain whitespace"
fi

if [[ ! "${image_tag}" =~ ^[A-Za-z0-9_.-]{1,128}$ ]]; then
  fail "image tag is not a valid ECR tag"
fi

digest="$(
  # ECR is the source of truth for the manifest digest; the workflow does not
  # derive or trust a digest from local Docker output.
  aws ecr describe-images \
    --repository-name "${repository_name}" \
    --image-ids "imageTag=${image_tag}" \
    --region "${aws_region}" \
    --query "imageDetails[0].imageDigest" \
    --output text
)"

if [[ -z "${digest}" || "${digest}" == "None" ]]; then
  fail "no image digest found for ${repository_name}:${image_tag}"
fi

if [[ ! "${digest}" =~ ^sha256:[a-f0-9]{64}$ ]]; then
  fail "resolved digest has unexpected format: ${digest}"
fi

printf '%s\n' "${digest}"
