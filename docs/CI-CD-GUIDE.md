# CI/CD Pipeline Guide — Spring Boot Showcase

Complete step-by-step reference for the production-style pipeline in this repository.

---

## Table of Contents

1. [Architecture Overview](#1-architecture-overview)
2. [Stage 1: GitHub (Source Control)](#2-stage-1-github-source-control)
3. [Stage 2: Jenkins (Build & Test)](#3-stage-2-jenkins-build--test)
4. [Stage 3: SonarQube (Quality Gate)](#4-stage-3-sonarqube-quality-gate)
5. [Stage 4: Docker (Multi-Stage Build)](#5-stage-4-docker-multi-stage-build)
6. [Stage 5: Trivy (Security Scan)](#6-stage-5-trivy-security-scan)
7. [Stage 6: GitHub Container Registry (GHCR)](#7-stage-6-github-container-registry-ghcr)
8. [Stage 7: Kubernetes + Helm (Deploy)](#8-stage-7-kubernetes--helm-deploy)
9. [Common Errors & Debugging](#9-common-errors--debugging)
10. [Production Best Practices](#10-production-best-practices)

---

## 1. Architecture Overview

```
┌─────────┐    ┌─────────┐    ┌───────────┐    ┌────────┐    ┌───────┐    ┌─────────┐    ┌──────────────┐
│ GitHub  │───▶│ Jenkins │───▶│ SonarQube │───▶│ Docker │───▶│ Trivy │───▶│   GHCR   │───▶│ K8s + Helm   │
│  Push   │    │ Build   │    │ Quality   │    │ Image  │    │ Scan  │    │  Push   │    │   Deploy     │
└─────────┘    └─────────┘    └───────────┘    └────────┘    └───────┘    └─────────┘    └──────────────┘
```

| Stage | Category | Fail condition |
|-------|----------|----------------|
| Maven verify | CI / build | Unit tests fail |
| SonarQube Quality Gate | Quality gate | Coverage, bugs, code smells exceed thresholds |
| Trivy | Security gate | HIGH or CRITICAL CVEs in image |
| Helm deploy | Registry / deploy | Pods not ready within timeout |

---

## 2. Stage 1: GitHub (Source Control)

### Setup steps

1. **Create a GitHub repository** and push this project:
   ```bash
   cd spring-boot-cicd
   git remote add origin git@github.com:YOUR_USER/spring-boot-cicd.git
   git add .
   git commit -m "Initial CI/CD showcase project"
   git push -u origin main
   ```

2. **Branch strategy** (recommended):
   - `main` — deploys to production (Kubernetes)
   - `develop` — runs CI only (no deploy stage)
   - Feature branches — PR triggers pipeline

3. **Webhook to Jenkins**:
   - Jenkins job → *Build Triggers* → *GitHub hook trigger for GITScm polling*
   - GitHub repo → *Settings* → *Webhooks* → Add:
     - Payload URL: `https://jenkins.example.com/github-webhook/`
     - Content type: `application/json`
     - Events: *Just the push event*

4. **Protect `main`**:
   - Require status checks (Jenkins build) before merge
   - Require PR reviews

---

## 3. Stage 2: Jenkins (Build & Test)

### Jenkins server setup

1. **Install Jenkins** (Docker example):
   ```bash
   docker run -d --name jenkins \
     -p 8080:8080 -p 50000:50000 \
     -v jenkins_home:/var/jenkins_home \
     -v /var/run/docker.sock:/var/run/docker.sock \
     jenkins/jenkins:lts-jdk17
   ```

2. **Required plugins** (Manage Jenkins → Plugins):
   - Pipeline
   - Git / GitHub
   - SonarQube Scanner
   - Quality Gates
   - Docker Pipeline
   - Kubernetes CLI
   - JaCoCo
   - JUnit

3. **Global Tool Configuration** (Manage Jenkins → Tools):
   | Tool | Name | Version |
   |------|------|---------|
   | JDK | `JDK-17` | Temurin 17 |
   | Maven | `Maven-3.9` | 3.9.x |

4. **Credentials** (Manage Jenkins → Credentials):
   | ID | Type | Purpose |
   |----|------|---------|
   | `SonarQube` | Secret text (token) | SonarQube server auth |
   | `ghcr-credentials` | Username with password | GHCR push — username `hajar12-hub`, password = GitHub PAT (`write:packages`) |
   | `kubeconfig-k8s` | Secret file | Kubernetes cluster access |

5. **SonarQube server** (Manage Jenkins → System):
   - Name: `SonarQube`
   - Server URL: `http://sonarqube:9000`
   - Server authentication token: `SonarQube` credential

6. **Create Pipeline job**:
   - New Item → Pipeline
   - *Pipeline script from SCM* → Git → repo URL → branch `*/main`
   - Script Path: `Jenkinsfile`

### Jenkinsfile stage syntax explained

#### Checkout
```groovy
stage('Checkout') {
    steps {
        checkout scm   // clones the repo; uses SCM config from job
    }
}
```

#### Maven build & unit test
```groovy
stage('Build & Unit Test') {
    steps {
        sh '''
            mvn clean verify -B \
                -DskipITs \
                -Dmaven.test.failure.ignore=false
        '''
    }
    post {
        always {
            junit testResults: '**/target/surefire-reports/*.xml'
            jacoco execPattern: '**/target/jacoco.exec'
        }
    }
}
```

| Flag | Meaning |
|------|---------|
| `clean verify` | Compile, test, package JAR, run JaCoCo report |
| `-B` | Batch mode (non-interactive, CI-friendly) |
| `-DskipITs` | Skip integration tests (optional separate stage) |
| `junit` | Publish test results in Jenkins UI |
| `jacoco` | Publish code coverage report |

#### SonarQube analysis
```groovy
stage('SonarQube Analysis') {
    steps {
        withSonarQubeEnv('SonarQube') {   // injects SONAR_TOKEN
            sh 'mvn sonar:sonar -B -Dsonar.projectKey=spring-boot-cicd'
        }
    }
}
```

#### Quality Gate (blocks pipeline)
```groovy
stage('Quality Gate') {
    steps {
        timeout(time: 10, unit: 'MINUTES') {
            waitForQualityGate abortPipeline: true
        }
    }
}
```

`waitForQualityGate` polls SonarQube until the webhook reports pass/fail. **This is where webhook delays cause issues** — see [Section 9](#9-common-errors--debugging).

#### Docker build
```groovy
stage('Build Docker Image') {
    steps {
        sh "docker build -t ${FULL_IMAGE} ."
    }
}
```

#### Trivy scan (blocks on HIGH/CRITICAL)
```groovy
stage('Trivy Scan') {
    steps {
        sh """
            trivy image \
                --severity HIGH,CRITICAL \
                --exit-code 1 \
                --ignore-unfixed \
                ${FULL_IMAGE}
        """
    }
}
```

#### GHCR push
```groovy
stage('Push to GHCR') {
    steps {
        withCredentials([usernamePassword(
            credentialsId: 'ghcr-credentials',
            usernameVariable: 'GHCR_USER',
            passwordVariable: 'GHCR_TOKEN'
        )]) {
            sh """
                echo \$GHCR_TOKEN | docker login ghcr.io -u \$GHCR_USER --password-stdin
                docker push ${FULL_IMAGE}
            """
        }
    }
}
```

The GitHub PAT must have `write:packages` (and `read:packages`) scopes. Keep `docker login` and `docker push` in the **same** `sh` block.

#### Helm deploy (main branch only)
```groovy
stage('Deploy to Kubernetes') {
    when { branch 'main' }
    steps {
        withKubeConfig([credentialsId: 'kubeconfig-k8s']) {
            sh """
                helm upgrade --install spring-boot-cicd ./helm/spring-boot-cicd \
                    --namespace spring-boot-cicd --create-namespace \
                    --set image.repository=ghcr.io/hajar12-hub/spring-boot-cicd \
                    --set image.tag=${IMAGE_TAG} \
                    --set imagePullSecrets[0].name=ghcr-registry-secret \
                    --wait --atomic
            """
        }
    }
}
```

`--atomic` rolls back automatically if the deploy fails.

---

## 4. Stage 3: SonarQube (Quality Gate)

### Setup steps

1. **Run SonarQube** (Docker):
   ```bash
   docker run -d --name sonarqube \
     -p 9000:9000 \
     -e SONAR_ES_BOOTSTRAP_CHECKS_DISABLE=true \
     sonarqube:lts-community
   ```

2. **Initial login**: `admin` / `admin` → change password.

3. **Create project**:
   - *Projects* → *Create project manually*
   - Project key: `spring-boot-cicd` (must match `sonar-project.properties`)

4. **Generate token**: *My Account* → *Security* → Generate token → add to Jenkins credential `SonarQube`.

5. **Configure Quality Gate** (*Quality Gates* → *Sonar way*):
   - Coverage on new code < 80% → fail
   - Duplicated lines > 3% → fail
   - Maintainability/B Reliability/Security rating worse than A → fail

6. **Webhook for Jenkins** (*Administration* → *Webhooks*):
   - URL: `http://jenkins:8080/sonarqube-webhook/`
   - If Jenkins is not reachable from SonarQube container, use host IP or configure `waitForQualityGate` timeout (already set to 10 min in Jenkinsfile).

7. **Add SonarQube Maven plugin** (optional — can use `sonar:sonar` goal via CLI scanner):
   Add to `pom.xml` if needed:
   ```xml
   <plugin>
       <groupId>org.sonarsource.scanner.maven</groupId>
       <artifactId>sonar-maven-plugin</artifactId>
       <version>4.0.0.4121</version>
   </plugin>
   ```

---

## 5. Stage 4: Docker (Multi-Stage Build)

See `Dockerfile` in the repo root.

### Stage 1 — Maven build (`AS build`)

```dockerfile
FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /app
COPY pom.xml .
RUN mvn dependency:go-offline -B    # cache layer: deps only rebuild when pom changes
COPY src ./src
RUN mvn clean package -DskipTests -B && cp target/*.jar app.jar
```

**Why multi-stage?**
- Build image: ~700 MB (Maven + JDK + sources)
- Runtime image: ~180 MB (JRE Alpine only)
- No Maven or source code in production image → smaller attack surface

### Stage 2 — JRE runtime (`AS runtime`)

```dockerfile
FROM eclipse-temurin:17-jre-alpine AS runtime
RUN addgroup -S spring && adduser -S spring -G spring
USER spring:spring
WORKDIR /app
COPY --from=build /app/app.jar app.jar
EXPOSE 8080
ENV JAVA_OPTS="-XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0"
ENTRYPOINT ["sh", "-c", "java $JAVA_OPTS -jar app.jar"]
```

| Practice | Why |
|----------|-----|
| Non-root user | Security — container escape has limited privileges |
| `-XX:+UseContainerSupport` | JVM respects K8s memory limits |
| `MaxRAMPercentage=75.0` | Leave headroom for native memory / metaspace |
| `.dockerignore` | Excludes `target/`, `.git` — faster builds |

### Build locally

```bash
docker build -t spring-boot-cicd:local .
docker run -p 8080:8080 spring-boot-cicd:local
curl http://localhost:8080/actuator/health
```

---

## 6. Stage 5: Trivy (Security Scan)

### Install on Jenkins agent

```bash
# macOS
brew install trivy

# Linux
curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sh -s -- -b /usr/local/bin
```

### Scan policies

| Flag | Effect |
|------|--------|
| `--severity HIGH,CRITICAL` | Only report high-severity issues |
| `--exit-code 1` | Fail the pipeline if vulnerabilities found |
| `--ignore-unfixed` | Skip CVEs with no patched base image yet |

### Optional: `.trivyignore`

```
# Accept known false positive until base image updates
CVE-2024-XXXXX
```

---

## 7. Stage 6: GitHub Container Registry (GHCR)

Images are published to **`ghcr.io/hajar12-hub/spring-boot-cicd`**.

### Setup steps

1. **Create a GitHub Personal Access Token (PAT)**:
   - GitHub → *Settings* → *Developer settings* → *Personal access tokens*
   - Scopes required: `write:packages`, `read:packages`
   - For Kubernetes pull access, the same PAT (with `read:packages`) is used in the cluster secret

2. **Make the package public** (optional, for portfolio demos):
   - GitHub → your profile → *Packages* → `spring-boot-cicd` → *Package settings* → *Change visibility*

3. **Jenkins credential** (`ghcr-credentials`):
   - Type: *Username with password*
   - Username: `hajar12-hub`
   - Password: your GitHub PAT

4. **First push** (manual or via pipeline):
   ```bash
   echo $GHCR_TOKEN | docker login ghcr.io -u hajar12-hub --password-stdin
   docker build -t ghcr.io/hajar12-hub/spring-boot-cicd:latest .
   docker push ghcr.io/hajar12-hub/spring-boot-cicd:latest
   ```

5. **Kubernetes pull secret** (required for private packages):
   ```bash
   export GHCR_USERNAME=hajar12-hub
   export GHCR_TOKEN=<your-pat-with-read:packages>
   ./scripts/setup-ghcr-secret.sh
   ```
   Re-run the script when you rotate the PAT. For production, consider a CronJob that refreshes the secret.

6. **GitHub Actions push** (`.github/workflows/ci.yml`):
   - On push to `main`/`master`, the workflow pushes to GHCR using the built-in `GITHUB_TOKEN` with `packages: write` permission
   - No extra secrets needed for CI push if the repo belongs to `hajar12-hub`

---

## 8. Stage 7: Kubernetes + Helm (Deploy)

### Helm chart structure

```
helm/spring-boot-cicd/
├── Chart.yaml              # Chart metadata (name, version)
├── values.yaml             # Default configuration (overridable per env)
└── templates/
    ├── _helpers.tpl        # Reusable template functions (labels, names)
    ├── configmap.yaml      # application.properties as ConfigMap
    ├── secret.yaml         # Optional Kubernetes Secret (DB passwords, etc.)
    ├── deployment.yaml     # Pod spec, probes, volumes
    ├── service.yaml        # ClusterIP Service (port 80 → 8080)
    ├── serviceaccount.yaml # Dedicated SA (RBAC-ready)
    └── hpa.yaml            # HorizontalPodAutoscaler (optional)
```

### Key templates

#### ConfigMap (`configmap.yaml`)

Renders `values.yaml` → `config` block into `application.properties`:

```yaml
data:
  application.properties: |
    spring.application.name=spring-boot-cicd
    server.port=8080
    ...
```

Mounted at `/config/` in the pod; Spring Boot loads via:
```
SPRING_CONFIG_ADDITIONAL_LOCATION=file:/config/
```

#### Deployment (`deployment.yaml`)

- **Rolling update**: `maxSurge: 1`, `maxUnavailable: 0` — zero-downtime deploys
- **Liveness probe**: `/actuator/health/liveness` — restart unhealthy pods
- **Readiness probe**: `/actuator/health/readiness` — remove from Service endpoints until ready
- **Config checksum annotation**: triggers pod restart when ConfigMap changes

#### Service (`service.yaml`)

```yaml
type: ClusterIP
port: 80
targetPort: 8080
```

#### values.yaml overrides (per environment)

```bash
# Staging
helm upgrade --install spring-boot-cicd ./helm/spring-boot-cicd \
  -f helm/spring-boot-cicd/values.yaml \
  -f helm/spring-boot-cicd/values-staging.yaml \
  --set image.tag=42-abc1234

# Production — enable secrets
helm upgrade --install spring-boot-cicd ./helm/spring-boot-cicd \
  --set secrets.enabled=true \
  --set secrets.data.DB_PASSWORD=changeme
```

### Kubernetes cluster setup (summary)

Any Kubernetes cluster works (cloud-managed, bare-metal, or local). Example with a generic cluster:

```bash
# Point kubectl at your cluster (kubeconfig from your provider)
kubectl cluster-info

# Create GHCR pull secret before deploy
export GHCR_USERNAME=hajar12-hub
export GHCR_TOKEN=<your-pat>
./scripts/setup-ghcr-secret.sh

helm upgrade --install spring-boot-cicd ./helm/spring-boot-cicd \
  --namespace spring-boot-cicd --create-namespace
```

### Minikube (local)

```bash
minikube start
./scripts/deploy-minikube.sh
kubectl -n spring-boot-cicd port-forward svc/spring-boot-cicd 8080:80
curl http://localhost:8080/api/v1/health
```

---

## 9. Common Errors & Debugging

### SonarQube webhook delays

**Symptom**: `waitForQualityGate` times out after 10 minutes; analysis succeeded in SonarQube UI but Jenkins never got the webhook.

**Causes**:
- Jenkins URL not reachable from SonarQube container
- Webhook URL misconfigured
- Firewall / reverse proxy blocking POST to `/sonarqube-webhook/`

**Debug**:
```bash
# In SonarQube: Administration → Webhooks → Recent Deliveries
# Check HTTP status code and response body

# From SonarQube container, test connectivity:
docker exec sonarqube curl -v http://jenkins:8080/sonarqube-webhook/

# Jenkins logs:
docker logs jenkins 2>&1 | grep -i sonar
```

**Fixes**:
1. Use internal Docker network hostname (`jenkins` not `localhost`)
2. Increase timeout: `timeout(time: 15, unit: 'MINUTES')`
3. Fallback: poll SonarQube API directly (less ideal):
   ```groovy
   script {
       def qg = waitForQualityGate abortPipeline: false
       if (qg.status != 'OK') { error "Quality Gate failed: ${qg.status}" }
   }
   ```

---

### GHCR auth errors in Jenkins

**Symptom**:
```
Error response from daemon: login attempt failed with status: 401 Unauthorized
```
or
```
denied: permission_denied
```

**Causes**:
- Expired or revoked GitHub PAT
- PAT missing `write:packages` scope
- Wrong username (must match GitHub account owning the package, e.g. `hajar12-hub`)
- Docker login ran in one shell step but push in another without persisted auth
- Package visibility is private but PAT lacks `read:packages`

**Debug**:
```bash
# On Jenkins agent:
echo $GHCR_TOKEN | docker login ghcr.io -u hajar12-hub --password-stdin
docker pull ghcr.io/hajar12-hub/spring-boot-cicd:latest
```

**Fixes**:
1. Verify Jenkins credential `ghcr-credentials`: username `hajar12-hub`, password = valid PAT
2. Regenerate PAT with `write:packages` and `read:packages` scopes
3. Keep `docker login` and `docker push` in the **same** `sh` block (as in Jenkinsfile)
4. On Kubernetes, refresh pull secret: `./scripts/setup-ghcr-secret.sh`

---

### Kubernetes ImagePullBackOff

**Symptom**:
```bash
kubectl describe pod <pod-name>
# Events:
# Failed to pull image: rpc error: code = NotFound / unauthorized
# Back-off pulling image
```

**Causes**:
| Cause | Indicator |
|-------|-----------|
| Wrong image tag | `manifest unknown` |
| GHCR auth failed | `401 Unauthorized` or `denied` |
| Missing imagePullSecret | `no pull secrets` in describe output |
| Wrong registry URL | typo in `values.yaml` |
| Image never pushed | pipeline failed before Push stage |

**Debug**:
```bash
kubectl -n spring-boot-cicd get pods
kubectl -n spring-boot-cicd describe pod <pod-name>
kubectl -n spring-boot-cicd get events --sort-by='.lastTimestamp'

# Verify secret exists
kubectl -n spring-boot-cicd get secret ghcr-registry-secret -o yaml

# Test pull manually
echo $GHCR_TOKEN | docker login ghcr.io -u hajar12-hub --password-stdin
docker pull ghcr.io/hajar12-hub/spring-boot-cicd:latest
```

**Fixes**:
1. Run `./scripts/setup-ghcr-secret.sh` to create or refresh GHCR credentials
2. Verify `image.repository` and `image.tag` in Helm values match the pushed image
3. Ensure `imagePullSecrets` references `ghcr-registry-secret` in Deployment
4. For Minikube local images: use `imagePullPolicy: IfNotPresent` and `minikube image load`

---

### Other common issues

| Error | Quick fix |
|-------|-----------|
| `CrashLoopBackOff` | Check logs: `kubectl logs <pod> --previous`; often probe hits before app starts — increase `initialDelaySeconds` |
| Helm `--atomic` rollback | `helm history spring-boot-cicd`; `helm rollback spring-boot-cicd <revision>` |
| Maven tests fail in CI but pass locally | Check JDK version in Jenkins tools config matches local (17) |
| Trivy false positives on Alpine | Update base image or add CVE to `.trivyignore` with ticket reference |

---

## 10. Production Best Practices

### Secrets management

**Never commit secrets to Git.** Options:

| Approach | When to use |
|----------|-------------|
| Kubernetes Secrets + Sealed Secrets | GitOps with encrypted secrets in repo |
| External Secrets Operator | Production clusters with a backing secret store |
| HashiCorp Vault | Multi-cloud, dynamic secrets |
| CI/CD inject at deploy time | `--set secrets.data.KEY=value` from Jenkins credential |

Example with Sealed Secrets:
```bash
kubectl create secret generic spring-boot-cicd-db \
  --from-literal=DB_PASSWORD=changeme \
  --dry-run=client -o yaml | kubeseal -o yaml > sealed-secret.yaml
```

### Rollback strategy

1. **Helm revision history**:
   ```bash
   helm history spring-boot-cicd -n spring-boot-cicd
   helm rollback spring-boot-cicd 3 -n spring-boot-cicd
   ```

2. **`--atomic` flag**: auto-rollback if readiness probe fails during deploy.

3. **Keep `revisionHistoryLimit: 5`** in Deployment — allows quick `kubectl rollout undo`.

4. **Immutable image tags**: use `BUILD_NUMBER-GIT_SHA`, never overwrite `latest` in production deploys.

5. **Blue/green or canary** (advanced): use Argo Rollouts or Flagger with Helm.

### Liveness & readiness probes (Spring Boot Actuator)

Configured in `application.properties`:
```properties
management.endpoint.health.probes.enabled=true
management.health.livenessState.enabled=true
management.health.readinessState.enabled=true
```

Helm `values.yaml` probe paths:
```yaml
probes:
  liveness:
    path: /actuator/health/liveness
    initialDelaySeconds: 30   # allow JVM startup
  readiness:
    path: /actuator/health/readiness
    initialDelaySeconds: 20
```

| Probe | Purpose | Failure action |
|-------|---------|------------------|
| Liveness | Is the JVM alive? | Kubelet restarts container |
| Readiness | Can it serve traffic? | Removed from Service endpoints |

**Tip**: Do not point liveness at endpoints that call external dependencies (DB). Readiness can check DB; liveness should stay lightweight.

### Additional production checklist

- [ ] Resource requests/limits set (prevent noisy neighbor, OOM)
- [ ] PodDisruptionBudget for HA during node drains
- [ ] NetworkPolicy to restrict ingress/egress
- [ ] Centralized logging (ELK, Loki, or similar)
- [ ] Metrics via Prometheus ServiceMonitor on `/actuator/prometheus`
- [ ] GHCR + Trivy in pipeline (defense in depth)
- [ ] Jenkins credentials scoped per job, rotated regularly
- [ ] Separate K8s namespaces per environment

---

## Next Steps

1. Verify `ghcr.io/hajar12-hub/spring-boot-cicd` is configured in `Jenkinsfile` and `helm/spring-boot-cicd/values.yaml`
2. Create Jenkins credential `ghcr-credentials` (username `hajar12-hub`, PAT with `write:packages`)
3. Stand up Jenkins + SonarQube locally: `docker compose up -d` (see root `docker-compose.yml` and README)
4. Create GitHub repo, push code, and configure Jenkins webhook
5. Run `./scripts/setup-ghcr-secret.sh` on your Kubernetes cluster before the first deploy
6. Run the Jenkins pipeline on a feature branch (CI only), then merge to `main` for full deploy

For questions about a specific stage, open the corresponding file in this repo — each artifact maps 1:1 to a pipeline stage.
