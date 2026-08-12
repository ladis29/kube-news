# .NET

> **⚠️ Status: NÃO validado.** Diferente de `node.md`, `python.md` e `go.md`, este arquivo foi
> escrito a partir de conhecimento geral e **não** passou por build/up/teste real nas evals da
> skill. Trate como ponto de partida bem fundamentado, não como padrão comprovado — e siga a
> etapa 3 do SKILL.md com rigor extra, porque é ela que vai provar se isto funciona.

## Imagens base

Use a versão do `<TargetFramework>` do `.csproj`. São duas imagens diferentes — SDK para
compilar, ASP.NET runtime para rodar:

```dockerfile
FROM mcr.microsoft.com/dotnet/sdk:8.0-alpine AS builder
FROM mcr.microsoft.com/dotnet/aspnet:8.0-alpine
```

Para app de console (sem web), o runtime é `dotnet/runtime:8.0-alpine`. Para binário
self-contained/AOT, o runtime pode ser `dotnet/runtime-deps` ou até `alpine`.

## Build e cópia entre estágios

O `restore` separado é o que dá cache: dependências mudam muito menos que o código.

```dockerfile
WORKDIR /src
COPY *.sln ./
COPY src/App/*.csproj src/App/
RUN dotnet restore
COPY . .
RUN dotnet publish src/App/App.csproj -c Release -o /app/publish --no-restore
```

```dockerfile
COPY --from=builder /app/publish .
```

Use `dotnet publish`, não `dotnet build`: o publish resolve as dependências e gera a árvore
pronta para execução. `--no-restore` evita refazer o restore que já rodou na camada anterior.

Em solução com vários projetos, copie cada `.csproj` individualmente antes do `restore` — é
chato, mas é o que preserva o cache.

## Usuário não-root

As imagens .NET 8+ já trazem um usuário `app`:

```dockerfile
USER app
```

Em versões anteriores, crie: `RUN adduser -D -u 10001 app`.

## Env vars

```dockerfile
ENV ASPNETCORE_URLS=http://+:8080 \
    DOTNET_RUNNING_IN_CONTAINER=true \
    DOTNET_gcServer=0
```

`ASPNETCORE_URLS` é obrigatório: por padrão o Kestrel escuta em `localhost`, que dentro do
container só aceita conexões do próprio container — a porta parece publicada e nada responde.
O `+` faz escutar em todas as interfaces.

`DOTNET_gcServer=0` (workstation GC) costuma ser melhor em container pequeno; o server GC aloca
heaps por CPU e consome muito mais memória do que um container com limite baixo tolera.

Desde o .NET 8, a porta padrão do container é 8080 (antes era 80), porque o usuário não-root não
pode bindar portas privilegiadas.

## HEALTHCHECK

As imagens alpine não têm `curl`. Se a aplicação registra health checks
(`app.MapHealthChecks("/health")`):

```dockerfile
HEALTHCHECK --interval=15s --timeout=5s --start-period=30s --retries=5 \
    CMD wget -qO- http://127.0.0.1:8080/health || exit 1
```

O `wget` do BusyBox já vem na base alpine — não precisa de `apk add`. Em imagens não-alpine
(Debian/UBI), use `curl`, ou publique um health check como subcomando da própria aplicação.

## CMD

```dockerfile
ENTRYPOINT ["dotnet", "App.dll"]
```

Se o publish foi self-contained (`-p:PublishSingleFile=true -r linux-musl-x64`), o entrypoint é
o executável direto: `ENTRYPOINT ["./App"]`.

## .dockerignore

```
.git
.gitignore
bin/
obj/
*.user
.env
.env.*
appsettings.Development.json
Dockerfile
.dockerignore
docker-compose.yml
*.md
.vs
.idea
.vscode
```

`bin/` e `obj/` são críticos: além de pesados, os artefatos compilados no host (possivelmente
para outro RID) podem confundir o build dentro da imagem.

## Exemplo completo

```dockerfile
FROM mcr.microsoft.com/dotnet/sdk:8.0-alpine AS builder
WORKDIR /src
COPY *.csproj ./
RUN dotnet restore
COPY . .
RUN dotnet publish -c Release -o /app/publish --no-restore

FROM mcr.microsoft.com/dotnet/aspnet:8.0-alpine
WORKDIR /app
COPY --from=builder /app/publish .
USER app
ENV ASPNETCORE_URLS=http://+:8080
EXPOSE 8080
HEALTHCHECK --interval=15s --timeout=5s --start-period=30s --retries=5 \
    CMD wget -qO- http://127.0.0.1:8080/health || exit 1
ENTRYPOINT ["dotnet", "App.dll"]
```
