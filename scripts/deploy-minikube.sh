#!/usr/bin/env bash
# Local Minikube deployment helper
set -euo pipefail

RELEASE="${RELEASE:-spring-boot-cicd}"
NAMESPACE="${NAMESPACE:-spring-boot-cicd}"
IMAGE="${IMAGE:-spring-boot-cicd:local}"

echo "Building image..."
docker build -t "${IMAGE}" .

echo "Loading into Minikube..."
minikube image load "${IMAGE}"

echo "Deploying with Helm..."
helm upgrade --install "${RELEASE}" ./helm/spring-boot-cicd \
  --namespace "${NAMESPACE}" \
  --create-namespace \
  --set image.repository="${IMAGE%%:*}" \
  --set image.tag="${IMAGE##*:}" \
  --set image.pullPolicy=IfNotPresent \
  --set-json 'imagePullSecrets=[]' \
  --wait --timeout 5m

echo "Port-forward: kubectl -n ${NAMESPACE} port-forward svc/${RELEASE} 8080:80"
echo "Test: curl http://localhost:8080/api/v1/health"
