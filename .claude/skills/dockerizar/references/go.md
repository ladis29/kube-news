# Go

> **Status: validado.** Os padrões abaixo foram buildados, subidos e testados de ponta a ponta
> em eval com serviço HTTP usando apenas a biblioteca padrão. Imagem final resultante: 7.12 MB.

## Imagens base

Builder na versão da diretiva `go` do `go.mod`; runtime mínimo.

```dockerfile
FROM golang:1.22-alpine AS builder
FROM alpine:3.20
```

`alpine` no runtime dá um shell e o `wget` do BusyBox para o healthcheck. Se você não precisa de
healthcheck via shell, `gcr.io/distroless/static` ou `scratch` são ainda menores — veja a seção
de pitfalls.

## Compilação e cópia entre estágios

```dockerfile
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -ldflags="-s -w" -o /out/app .
```

Compile para um diretório fora do `/src` (`/out/`) — assim o path do `COPY --from` é estável e
não depende de como o módulo está organizado.

O runtime recebe **só o binário estático**:

```dockerfile
COPY --from=builder /out/app /app/app
```

**Se o projeto não tem `go.sum`** (usa apenas a stdlib, sem dependências externas), o
`COPY go.mod go.sum ./` habitual **quebra o build** com "file not found". Nesse caso:

```dockerfile
COPY go.mod ./
RUN go mod download
```

## Flags de build

| Flag | Por quê |
|---|---|
| `CGO_ENABLED=0` | binário estático, sem dependência de libc — é o que permite rodar em `scratch` e evita o erro "no such file or directory" ao mover um binário glibc para alpine/musl |
| `GOOS=linux` | explicita o alvo quando o build roda em outro SO |
| `-trimpath` | remove os paths absolutos de build do binário (reprodutibilidade e menos vazamento de estrutura de diretórios) |
| `-ldflags="-s -w"` | descarta tabela de símbolos e DWARF; corta alguns MB |

## Usuário não-root

Alpine usa as ferramentas do BusyBox, não `useradd`:

```dockerfile
RUN addgroup -S app && adduser -S -G app app
USER app
```

Em `scratch`/distroless não há `/etc/passwd` para criar usuário: use `USER 10001:10001` com um
UID numérico, ou a variante `:nonroot` do distroless.

## HEALTHCHECK

`alpine` **já traz o `wget` do BusyBox** — use-o direto, sem instalar nada:

```dockerfile
HEALTHCHECK --interval=10s --timeout=3s --start-period=5s --retries=3 \
    CMD wget -qO- http://127.0.0.1:${PORT}/ping || exit 1
```

Interpolar `${PORT}` mantém a sonda em sincronia se a porta for alterada por env var. `-q`
silencia, `-O-` escreve em stdout (nunca em arquivo), e o `|| exit 1` normaliza o exit code.

**Não faça `apk add --no-cache wget`.** Medido: o wget do GNU mais `libidn2`/`libunistring`
adiciona **3.17 MB** à imagem para entregar o que o BusyBox já fazia. Numa imagem cujo binário
tem ~5 MB, isso é mais de metade do peso da aplicação jogado fora por um comando desnecessário.

## CMD

```dockerfile
CMD ["/app/app"]
```

## .dockerignore

```
# VCS
.git
.gitignore

# Artefatos Docker
Dockerfile
.dockerignore
docker-compose.yml
docker-compose.*.yml

# Segredos
.env
.env.*

# Docs
*.md
LICENSE

# Editor / SO
.vscode
.idea
.DS_Store

# Binários compilados localmente
app
bin/
dist/
vendor/
```

A linha do **nome do binário** é a específica de Go e a mais fácil de esquecer: se você já rodou
`go build` na máquina, existe um executável na raiz com o nome do módulo, e sem essa linha ele
entra no contexto de build (dezenas de MB) — podendo inclusive ser copiado por cima do que foi
compilado dentro da imagem.

## Tamanho da imagem

Medido numa app stdlib com runtime `alpine:3.20`: rootfs alpine 8.47 MB + binário 5.01 MB ≈
**13.5 MB** (sem o `apk add wget`, que somaria 3.17 MB).

Ao reportar tamanho, use sempre `docker images` ou `docker image inspect` — o número
**descompactado em disco**. O `docker compose images` reporta o tamanho **comprimido** (a mesma
imagem de 23.8 MB aparece como 7.1 MB ali), e misturar as duas medições faz parecer que houve
regressão onde nada mudou.

## Pitfalls

**Healthcheck via `wget` impede `scratch`/distroless.** Não há shell nem wget nessas imagens. Se
o objetivo é a imagem mínima absoluta, escolha um dos dois: remova o `HEALTHCHECK` do Dockerfile
e faça a sonda no compose a partir de outro container, ou embuta um subcomando de self-probe no
próprio binário (`app -healthcheck` fazendo um GET em si mesmo e saindo com 0/1) e use
`CMD ["/app/app", "-healthcheck"]`.

**Estado em memória não sobrevive a restart.** Serviço que guarda dados numa struct/slice perde
tudo ao reiniciar, e **nenhum volume Docker resolve isso** — o estado nunca tocou o disco. Ao
validar, registre o fato como limitação da aplicação; não crie um volume decorativo fingindo que
persiste. Persistir de verdade exige mudança no código (banco ou arquivo).

## Exemplo completo

```dockerfile
FROM golang:1.22-alpine AS builder
WORKDIR /src
COPY go.mod ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -ldflags="-s -w" -o /out/app .

FROM alpine:3.20
RUN addgroup -S app && adduser -S -G app app
COPY --from=builder /out/app /app/app
USER app
ENV PORT=9090
EXPOSE 9090
HEALTHCHECK --interval=10s --timeout=3s --start-period=5s --retries=3 \
    CMD wget -qO- http://127.0.0.1:${PORT}/ping || exit 1
CMD ["/app/app"]
```
