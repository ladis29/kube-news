# Ruby

> **⚠️ Status: NÃO validado.** Diferente de `node.md`, `python.md` e `go.md`, este arquivo foi
> escrito a partir de conhecimento geral e **não** passou por build/up/teste real nas evals da
> skill. Trate como ponto de partida bem fundamentado, não como padrão comprovado — e siga a
> etapa 3 do SKILL.md com rigor extra, porque é ela que vai provar se isto funciona.

## Imagens base

Use a versão do `.ruby-version` ou do `Gemfile`.

```dockerfile
FROM ruby:3.3-slim AS builder
FROM ruby:3.3-slim
```

Prefira `-slim` a `-alpine`: várias gems com extensão nativa (`pg`, `nokogiri`, `ffi`) esperam
glibc e compilam mal no musl.

## Dependências e cópia entre estágios

```dockerfile
WORKDIR /app
COPY Gemfile Gemfile.lock ./
RUN bundle config set --local without 'development test' \
    && bundle config set --local path /usr/local/bundle \
    && bundle install --jobs 4 --retry 3
```

```dockerfile
COPY --from=builder /usr/local/bundle /usr/local/bundle
COPY --chown=app:app . .
```

Gems com extensão nativa precisam de toolchain **só no builder**:

```dockerfile
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential libpq-dev && rm -rf /var/lib/apt/lists/*
```

O runtime ainda precisa das bibliotecas compartilhadas correspondentes (ex.: `libpq5`), sem o
`-dev`. É a pegadinha mais comum aqui: o build passa e o container quebra no boot com "cannot
open shared object file".

## Usuário não-root

```dockerfile
RUN groupadd --system app && useradd --system --gid app --home-dir /app app
USER app
```

## HEALTHCHECK

Sem `curl` na slim, use a stdlib:

```dockerfile
HEALTHCHECK --interval=10s --timeout=5s --start-period=20s --retries=5 \
    CMD ruby -rnet/http -e "exit(Net::HTTP.get_response(URI('http://127.0.0.1:3000/up')).code == '200' ? 0 : 1)" || exit 1
```

Rails 7.1+ já traz `/up` como endpoint de health. Em versões anteriores, use a rota que o
projeto define — não invente uma.

## Env vars

```dockerfile
ENV RAILS_ENV=production \
    RACK_ENV=production \
    RAILS_LOG_TO_STDOUT=true \
    RAILS_SERVE_STATIC_FILES=true \
    BUNDLE_WITHOUT="development:test"
```

`RAILS_LOG_TO_STDOUT` é o equivalente ao `PYTHONUNBUFFERED`: sem ele o Rails escreve em
`log/production.log` dentro do container e `docker compose logs` fica vazio.

## Assets e CMD

Precompile os assets no builder, nunca em runtime:

```dockerfile
RUN SECRET_KEY_BASE=dummy bundle exec rails assets:precompile
```

```dockerfile
CMD ["bundle", "exec", "puma", "-C", "config/puma.rb"]
```

Migrations não devem rodar no `CMD` — se você escalar para várias réplicas, todas tentam migrar
ao mesmo tempo. Rode como passo separado do deploy.

## .dockerignore

```
.git
.gitignore
log/*
tmp/*
.env
.env.*
config/master.key
config/credentials/*.key
node_modules
storage/*
Dockerfile
.dockerignore
docker-compose.yml
*.md
.idea
.vscode
```

`config/master.key` e as chaves de credentials são o item crítico: sem essas linhas você assa
a chave de descriptografia dos segredos da aplicação dentro da imagem.
