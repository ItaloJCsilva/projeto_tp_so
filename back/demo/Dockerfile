# ============================================================
# Estagio 1: build do jar com Maven + JDK 21
# ============================================================
FROM maven:3.9.16-eclipse-temurin-21 AS build

WORKDIR /build

# Copia o POM primeiro para aproveitar o cache de dependencias
COPY pom.xml .
RUN mvn -B -q dependency:go-offline

# Copia o codigo e gera o jar executavel sem rodar testes
COPY src ./src
RUN mvn -B clean package -DskipTests

# ============================================================
# Estagio 2: runtime minimo (JRE 21 Alpine, usuario nao-root)
# ============================================================
FROM eclipse-temurin:21.0.13_9-jre-alpine

# Usuario sem privilegios para executar a aplicacao
RUN addgroup -S app && adduser -S app -G app

WORKDIR /app

COPY --from=build --chown=app:app /build/target/*.jar /app/app.jar

USER app

# O perfil "docker" carrega application-docker.properties
ENV SPRING_PROFILES_ACTIVE=docker

EXPOSE 8080

# Readiness inclui o banco; o liveness nao depende do banco.
HEALTHCHECK --interval=15s --timeout=5s --start-period=60s --retries=5 \
  CMD wget -q -O /dev/null http://127.0.0.1:8080/actuator/health/readiness || exit 1

ENTRYPOINT ["java", "-XX:MaxRAMPercentage=75.0", "-jar", "/app/app.jar"]
