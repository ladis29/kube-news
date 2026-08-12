# Java

> **⚠️ Status: NÃO validado.** Diferente de `node.md`, `python.md` e `go.md`, este arquivo foi
> escrito a partir de conhecimento geral e **não** passou por build/up/teste real nas evals da
> skill. Trate como ponto de partida bem fundamentado, não como padrão comprovado — e siga a
> etapa 3 do SKILL.md com rigor extra, porque é ela que vai provar se isto funciona.

## Imagens base

Use a major do `<maven.compiler.release>`/`sourceCompatibility` ou do `<java.version>`.

```dockerfile
FROM maven:3.9-eclipse-temurin-21 AS builder
FROM eclipse-temurin:21-jre-alpine
```

O runtime usa **JRE**, não JDK — o compilador não tem por que ir para produção. Se o projeto usa
Gradle: `FROM gradle:8-jdk21 AS builder`.

## Build e cópia entre estágios

O ganho de cache em Java vem de baixar as dependências antes de copiar o source:

```dockerfile
WORKDIR /build
COPY pom.xml ./
RUN mvn -B dependency:go-offline
COPY src ./src
RUN mvn -B -DskipTests package
```

```dockerfile
COPY --from=builder /build/target/*.jar /app/app.jar
```

Gradle equivalente: `COPY build.gradle settings.gradle ./` + `RUN gradle dependencies --no-daemon`,
depois `RUN gradle bootJar --no-daemon` e copiar `build/libs/*.jar`.

`-DskipTests` no build da imagem é intencional: testes rodam na CI, não a cada `docker build`.

Para Spring Boot, extrair as camadas do jar melhora bastante o cache, já que as dependências
mudam muito menos que o código da aplicação:

```dockerfile
RUN java -Djarmode=layertools -jar target/app.jar extract --destination /extracted
```
e no runtime, copiar `dependencies/`, `spring-boot-loader/`, `snapshot-dependencies/` e
`application/` em COPYs separados, nessa ordem.

## Usuário não-root

```dockerfile
RUN addgroup -S app && adduser -S -G app app
USER app
```

(Na variante Alpine. Em imagens Debian/UBI: `groupadd --system app && useradd --system --gid app app`.)

## HEALTHCHECK

Spring Boot com Actuator expõe `/actuator/health`. A imagem JRE alpine não tem `curl`, mas
**já traz o `wget` do BusyBox** — use-o direto, sem `apk add` (o wget do GNU somaria ~3 MB à
toa). Nas imagens Debian/UBI, use o `curl`:

```dockerfile
HEALTHCHECK --interval=15s --timeout=5s --start-period=60s --retries=5 \
    CMD wget -qO- http://127.0.0.1:8080/actuator/health || exit 1
```

O `start-period` precisa ser generoso — a JVM mais o contexto do Spring costumam levar 30–60s
para ficar prontos, e um `start-period` curto derruba o container antes de ele subir.

## Flags da JVM

```dockerfile
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75.0 -XX:+UseContainerSupport"
```

`MaxRAMPercentage` é o ponto crítico em container: sem ele, a JVM dimensiona o heap por uma
fração da memória **da máquina**, não do limite do container, e o processo leva OOMKill sob
pressão. `UseContainerSupport` já é padrão em JDK 10+, mas explicitá-lo não custa.

## CMD

```dockerfile
CMD ["java", "-jar", "/app/app.jar"]
```

## .dockerignore

```
.git
.gitignore
target/
build/
.gradle/
*.jar
*.war
.env
.env.*
Dockerfile
.dockerignore
docker-compose.yml
*.md
.idea
.vscode
```

`target/`/`build/` são essenciais: sem eles o jar compilado no host entra no contexto e pode ser
copiado por cima do que a imagem construiu.

## Exemplo completo

```dockerfile
FROM maven:3.9-eclipse-temurin-21 AS builder
WORKDIR /build
COPY pom.xml ./
RUN mvn -B dependency:go-offline
COPY src ./src
RUN mvn -B -DskipTests package

FROM eclipse-temurin:21-jre-alpine
RUN addgroup -S app && adduser -S -G app app
COPY --from=builder /build/target/*.jar /app/app.jar
USER app
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75.0"
EXPOSE 8080
HEALTHCHECK --interval=15s --timeout=5s --start-period=60s --retries=5 \
    CMD wget -qO- http://127.0.0.1:8080/actuator/health || exit 1
CMD ["java", "-jar", "/app/app.jar"]
```
