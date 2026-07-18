#!/usr/bin/env bash
# Create or refresh a Kubernetes docker-registry secret for GHCR pull access.
# Requires a GitHub Personal Access Token (PAT) with read:packages scope.
set -euo pipefail

GHCR_REGISTRY="${GHCR_REGISTRY:-ghcr.io}"
GHCR_USERNAME="${GHCR_USERNAME:?Set GHCR_USERNAME e.g. hajar12-hub}"
GHCR_TOKEN="${GHCR_TOKEN:?Set GHCR_TOKEN to a GitHub PAT with read:packages scope}"
NAMESPACE="${NAMESPACE:-spring-boot-cicd}"
SECRET_NAME="${SECRET_NAME:-ghcr-registry-secret}"

kubectl create namespace "${NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -

kubectl -n "${NAMESPACE}" create secret docker-registry "${SECRET_NAME}" \
  --docker-server="${GHCR_REGISTRY}" \
  --docker-username="${GHCR_USERNAME}" \
  --docker-password="${GHCR_TOKEN}" \
  --dry-run=client -o yaml | kubectl apply -f -

echo "GHCR secret '${SECRET_NAME}' updated in namespace '${NAMESPACE}'"
