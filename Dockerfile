# =============================================================================
# Stage 1: Build — compile and package the Spring Boot JAR with Maven
# =============================================================================
FROM maven:3.9-eclipse-temurin-17 AS build

WORKDIR /app

# Cache dependencies: copy POM first, download deps, then copy sources
COPY pom.xml .
RUN mvn dependency:go-offline -B

COPY src ./src
RUN mvn clean package -DskipTests -B && \
    cp target/*.jar app.jar

# =============================================================================
# Stage 2: Runtime — minimal JRE image (no Maven, no source code)
# =============================================================================
FROM eclipse-temurin:17-jre AS runtime

RUN groupadd -r appgroup && useradd -r -g appgroup appuser
USER appuser:appgroup

WORKDIR /app

COPY --from=build /app/app.jar app.jar

EXPOSE 8080

# JVM flags tuned for containers (respect cgroup memory limits)
ENV JAVA_OPTS="-XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0"

ENTRYPOINT ["sh", "-c", "java $JAVA_OPTS -jar app.jar"]