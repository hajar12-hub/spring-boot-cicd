#!/usr/bin/env bash
# Vérifie que le projet est complet et peut builder.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"

echo "=== Structure du projet ==="
required=(
  pom.xml
  Dockerfile
  Jenkinsfile
  docker-compose.yml
  src/main/java/com/devops/cicd/SpringBootCicdApplication.java
  helm/spring-boot-cicd/values.yaml
  scripts/setup-ghcr-secret.sh
  .github/workflows/ci.yml
)

missing=0
for f in "${required[@]}"; do
  if [[ -e "${f}" ]]; then
    echo "  OK  ${f}"
  else
    echo "  MANQUANT  ${f}"
    missing=$((missing + 1))
  fi
done

echo ""
echo "=== Build Docker (preuve que le projet marche) ==="
docker build -t spring-boot-cicd:verify .

echo ""
echo "=== Test rapide du conteneur ==="
cid=$(docker run -d -p 8080:8080 spring-boot-cicd:verify)
sleep 15
curl -sf http://localhost:8080/api/v1/health
docker stop "${cid}" >/dev/null

echo ""
if [[ ${missing} -eq 0 ]]; then
  echo "Projet OK — tous les fichiers sont présents et l'image Docker fonctionne."
else
  echo "Attention: ${missing} fichier(s) manquant(s)."
  exit 1
fi
