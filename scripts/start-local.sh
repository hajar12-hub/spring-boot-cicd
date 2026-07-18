#!/usr/bin/env bash
# Lance l'application Spring Boot en local (Maven wrapper ou Docker).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"

if [[ -x "./mvnw" ]]; then
  echo "==> Démarrage via Maven wrapper..."
  ./mvnw spring-boot:run
else
  echo "==> Démarrage via Docker..."
  docker build -t spring-boot-cicd:local .
  docker run --rm -p 8080:8080 spring-boot-cicd:local
fi
