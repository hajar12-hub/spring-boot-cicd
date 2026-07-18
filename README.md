# Spring Boot CI/CD Showcase

Production-style end-to-end CI/CD pipeline for a Spring Boot REST API — built to demonstrate DevOps skills for portfolio and interview discussions.

## Architecture

```mermaid
flowchart TB
    subgraph Dev["👩‍💻 Developer"]
        CODE[Spring Boot REST API<br/>Java 17 · Maven]
    end

    subgraph SCM["📦 Source Control"]
        GH[GitHub<br/>main · develop · PRs]
    end

    subgraph CI["⚙️ Continuous Integration"]
        direction TB
        JEN[Jenkins<br/>Declarative Pipeline]
        GHA[GitHub Actions<br/>Lightweight CI]
    end

    subgraph Quality["🔍 Quality & Security"]
        SONAR[SonarQube<br/>Quality Gate]
        TRIVY[Trivy<br/>CVE Scan HIGH/CRITICAL]
    end

    subgraph Registry["🐳 Container Registry"]
        DOCKER[Docker<br/>Multi-stage Build]
        GHCR[GitHub Container Registry<br/>ghcr.io]
    end

    subgraph Deploy["☸️ Deployment"]
        HELM[Helm Chart]
        K8S[Kubernetes<br/>Minikube or cluster]
    end

    CODE -->|git push| GH
    GH -->|webhook| JEN
    GH -->|workflow| GHA

    JEN -->|mvn verify| SONAR
    GHA -->|mvn verify| SONAR
    SONAR -->|gate pass| DOCKER
    DOCKER --> TRIVY
    TRIVY -->|scan pass| GHCR
    GHCR --> HELM
    HELM --> K8S

    GHA -->|build only| DOCKER
```

| Layer | Tools | Purpose |
|-------|-------|---------|
| Application | Spring Boot 3, Actuator, JaCoCo | REST API with health probes for K8s |
| CI (full) | Jenkins, Jenkinsfile | End-to-end pipeline with deploy |
| CI (light) | GitHub Actions | Build, test, Docker, Trivy on every PR |
| Quality | SonarQube | Code coverage, bugs, security rating gate |
| Security | Trivy | Block images with HIGH/CRITICAL CVEs |
| Registry | GHCR | Container images at `ghcr.io/hajar12-hub/spring-boot-cicd` |
| Deploy | Helm, Kubernetes | Rolling updates, ConfigMap, probes |

## Quick Start (Local)

```bash
# Build and test
mvn clean verify

# Run locally
mvn spring-boot:run

# Test endpoints
curl http://localhost:8080/api/v1/health
curl http://localhost:8080/api/v1/items
```

## Local Jenkins + SonarQube Stack

Run the full CI toolchain locally with Docker Compose:

```bash
docker compose up -d
```

| Service | URL | Notes |
|---------|-----|-------|
| Jenkins | http://localhost:8080 | Initial password: `docker exec jenkins cat /var/jenkins_home/secrets/initialAdminPassword` |
| SonarQube | http://localhost:9000 | Login `admin` / `admin` (change on first login) |

**After first start — Jenkins setup:**

1. Install suggested plugins + create admin user
2. Install additional plugins: SonarQube Scanner, Quality Gates, Docker Pipeline, Kubernetes CLI, JaCoCo, JUnit
3. **Manage Jenkins → Tools:** configure `JDK-17` and `Maven-3.9`
4. **Manage Jenkins → Credentials:** add `ghcr-credentials` (Username with password — username `hajar12-hub`, password = GitHub PAT with `write:packages`)
5. **Manage Jenkins → System → SonarQube servers:** name `SonarQube`, URL `http://sonarqube:9000`, token credential
6. **SonarQube → Administration → Webhooks:** add `http://jenkins:8080/sonarqube-webhook/`
7. Create Pipeline job → *Pipeline script from SCM* → point to this repo → `Jenkinsfile`

Stop the stack:

```bash
docker compose down        # keep volumes
docker compose down -v     # remove all data
```

## GitHub Actions (Lightweight CI)

The [`.github/workflows/ci.yml`](.github/workflows/ci.yml) workflow runs automatically on push and pull requests:

| Job | What it does |
|-----|--------------|
| **Build & Unit Test** | `mvn clean verify`, publishes JUnit results, uploads JaCoCo report |
| **Docker Build & Trivy Scan** | Builds the image, fails on HIGH/CRITICAL vulnerabilities |
| **Push to GHCR** | On `main`/`master` only — pushes to `ghcr.io/hajar12-hub/spring-boot-cicd` |
| **SonarQube Analysis** | Optional — runs when repository secrets are set |

**Optional SonarQube secrets** (Settings → Secrets → Actions):

| Secret | Example |
|--------|---------|
| `SONAR_TOKEN` | Token from SonarQube → My Account → Security |
| `SONAR_HOST_URL` | `http://your-sonarqube:9000` or SonarCloud URL |

GitHub Actions covers build, test, security scanning, and GHCR push. Use the Jenkins pipeline for full Kubernetes deploy via Helm.

## Project Structure

```
spring-boot-cicd/
├── src/                    # Spring Boot application
├── Dockerfile              # Multi-stage Maven build + JRE runtime
├── docker-compose.yml      # Local Jenkins + SonarQube stack
├── Jenkinsfile             # Declarative pipeline (full CD)
├── .github/workflows/ci.yml # GitHub Actions (lightweight CI)
├── sonar-project.properties
├── helm/spring-boot-cicd/  # Kubernetes deployment chart
├── scripts/                # GHCR secret + Minikube helpers
└── docs/CI-CD-GUIDE.md     # Full setup, syntax, and troubleshooting
```

## Documentation

See **[docs/CI-CD-GUIDE.md](docs/CI-CD-GUIDE.md)** for:

- Step-by-step setup for each tool (Jenkins, SonarQube, GHCR, Kubernetes/Minikube)
- Jenkinsfile stage syntax explained
- Multi-stage Dockerfile breakdown
- Helm chart structure (Deployment, Service, ConfigMap, Secrets)
- Common errors and debugging (SonarQube webhooks, GHCR auth, ImagePullBackOff)
- Production best practices (probes, rollback, secrets)

## Configuration Checklist

Before running the full Jenkins pipeline:

| Variable | Location | Value |
|----------|----------|-------|
| `GHCR_REPOSITORY` | Jenkinsfile | `hajar12-hub/spring-boot-cicd` |
| `image.repository` | `helm/spring-boot-cicd/values.yaml` | `ghcr.io/hajar12-hub/spring-boot-cicd` |
| Jenkins credential `ghcr-credentials` | Jenkins UI | Username `hajar12-hub`, password = GitHub PAT (`write:packages`, `read:packages`) |
| Jenkins credential `kubeconfig-k8s` | Jenkins UI | Secret file — kubeconfig for your cluster |
| Jenkins credential `SonarQube` | Jenkins UI | SonarQube token |
| SonarQube project key | sonar-project.properties | `spring-boot-cicd` |

**Kubernetes pull secret** (before first deploy):

```bash
export GHCR_USERNAME=hajar12-hub
export GHCR_TOKEN=<your-github-pat-with-read:packages>
./scripts/setup-ghcr-secret.sh
```

## License

MIT — portfolio / learning use.
