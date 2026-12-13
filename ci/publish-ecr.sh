#!/usr/bin/env bash
set -euo pipefail

: "${AWS_REGION:?AWS_REGION is required}"
: "${PROJECT_NAME:?PROJECT_NAME is required}"
: "${IMAGE_TAG:?IMAGE_TAG is required}"

if [[ ! $IMAGE_TAG =~ ^[0-9a-f]{40}$ ]]; then
  printf 'Expected Git commit SHA.\n' >&2
  exit 1
fi

account=$(aws sts get-caller-identity --region "$AWS_REGION" --query Account --output text)
registry="$account.dkr.ecr.$AWS_REGION.amazonaws.com"

export DOCKER_CONFIG
DOCKER_CONFIG=$(mktemp -d)
trap 'rm -f -- "$DOCKER_CONFIG/config.json"; rmdir -- "$DOCKER_CONFIG"' EXIT

aws ecr get-login-password --region "$AWS_REGION" \
  | docker login --username AWS --password-stdin "$registry"

for component in backend frontend; do
  repository="$PROJECT_NAME/$component"
  image="$registry/$repository:$IMAGE_TAG"

  failure_code=$(aws ecr batch-get-image --region "$AWS_REGION" \
    --repository-name "$repository" --image-ids "imageTag=$IMAGE_TAG" \
    --query 'failures[0].failureCode' --output text)

  case "$failure_code" in
    None)
      printf 'Already published: %s\n' "$image"
      ;;
    ImageNotFound)
      docker tag "todo-$component:$IMAGE_TAG" "$image"
      docker push "$image"
      printf 'Published: %s\n' "$image"
      ;;
    *)
      printf 'ECR lookup failed for %s: %s\n' "$image" "$failure_code" >&2
      exit 1
      ;;
  esac
done