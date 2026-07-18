pipeline {
    agent any

    environment {
        GHCR_REGISTRY       = 'ghcr.io'
        GHCR_REPOSITORY     = 'hajar12-hub/spring-boot-cicd'
        IMAGE_TAG           = "${env.BUILD_NUMBER}-${env.GIT_COMMIT?.take(7) ?: 'local'}"
        FULL_IMAGE          = "${GHCR_REGISTRY}/${GHCR_REPOSITORY}:${IMAGE_TAG}"
        SONAR_HOST_URL      = 'http://sonarqube:9000'
        SONAR_PROJECT_KEY   = 'spring-boot-cicd'
        K8S_NAMESPACE       = 'spring-boot-cicd'
        HELM_RELEASE        = 'spring-boot-cicd'
        TRIVY_SEVERITY      = 'HIGH,CRITICAL'
    }

    options {
        buildDiscarder(logRotator(numToKeepStr: '20'))
        timestamps()
        timeout(time: 45, unit: 'MINUTES')
        disableConcurrentBuilds()
    }

    tools {
        maven 'Maven-3.9'
        jdk 'JDK-17'
    }

    stages {

        stage('Checkout') {
            steps {
                checkout scm
                script {
                    env.GIT_COMMIT = sh(returnStdout: true, script: 'git rev-parse --short HEAD').trim()
                    env.IMAGE_TAG = "${env.BUILD_NUMBER}-${env.GIT_COMMIT}"
                    env.FULL_IMAGE = "${GHCR_REGISTRY}/${GHCR_REPOSITORY}:${env.IMAGE_TAG}"
                }
            }
        }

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
                    junit allowEmptyResults: true, testResults: '**/target/surefire-reports/*.xml'
                    jacoco execPattern: '**/target/jacoco.exec'
                }
            }
        }

        stage('SonarQube Analysis') {
            steps {
                withSonarQubeEnv('SonarQube') {
                    sh '''
                        mvn sonar:sonar -B \
                            -Dsonar.projectKey=${SONAR_PROJECT_KEY} \
                            -Dsonar.host.url=${SONAR_HOST_URL}
                    '''
                }
            }
        }

        stage('Quality Gate') {
            steps {
                timeout(time: 10, unit: 'MINUTES') {
                    waitForQualityGate abortPipeline: true
                }
            }
        }

        stage('Build Docker Image') {
            steps {
                sh """
                    docker build -t ${FULL_IMAGE} .
                    docker tag ${FULL_IMAGE} ${GHCR_REGISTRY}/${GHCR_REPOSITORY}:latest
                """
            }
        }

        stage('Trivy Scan') {
            steps {
                sh """
                    trivy image \
                        --severity ${TRIVY_SEVERITY} \
                        --exit-code 1 \
                        --ignore-unfixed \
                        --format table \
                        ${FULL_IMAGE}
                """
            }
        }

        stage('Push to GHCR') {
            steps {
                withCredentials([usernamePassword(
                    credentialsId: 'ghcr-credentials',
                    usernameVariable: 'GHCR_USER',
                    passwordVariable: 'GHCR_TOKEN'
                )]) {
                    sh """
                        echo \$GHCR_TOKEN | docker login ${GHCR_REGISTRY} -u \$GHCR_USER --password-stdin

                        docker push ${FULL_IMAGE}
                        docker push ${GHCR_REGISTRY}/${GHCR_REPOSITORY}:latest
                    """
                }
            }
        }

        stage('Deploy to Kubernetes') {
            when {
                anyOf {
                    branch 'main'
                    branch 'master'
                }
            }
            steps {
                withKubeConfig([credentialsId: 'kubeconfig-k8s']) {
                    sh """
                        helm upgrade --install ${HELM_RELEASE} ./helm/spring-boot-cicd \
                            --namespace ${K8S_NAMESPACE} \
                            --create-namespace \
                            --set image.repository=${GHCR_REGISTRY}/${GHCR_REPOSITORY} \
                            --set image.tag=${IMAGE_TAG} \
                            --set imagePullSecrets[0].name=ghcr-registry-secret \
                            --wait --timeout 5m \
                            --atomic
                    """
                }
            }
        }
    }

    post {
        success {
            echo "Pipeline succeeded. Image: ${FULL_IMAGE}"
        }
        failure {
            echo 'Pipeline failed — check stage logs above.'
        }
        always {
            cleanWs()
        }
    }
}
