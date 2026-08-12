# PHP

> **⚠️ Status: NÃO validado.** Diferente de `node.md`, `python.md` e `go.md`, este arquivo foi
> escrito a partir de conhecimento geral e **não** passou por build/up/teste real nas evals da
> skill. Trate como ponto de partida bem fundamentado, não como padrão comprovado — e siga a
> etapa 3 do SKILL.md com rigor extra, porque é ela que vai provar se isto funciona.

## Imagens base

Use a versão de `require.php` no `composer.json`. Há duas arquiteturas possíveis:

- **`php:8.3-fpm-alpine`** — PHP-FPM, exige um Nginx na frente (dois serviços no compose).
- **`php:8.3-cli-alpine`** — servidor embutido do framework (Laravel Octane, RoadRunner,
  FrankenPHP). Mais simples para desenvolvimento e APIs.

Escolha pela arquitetura que o projeto já usa, não por preferência. Na dúvida em app web
tradicional, FPM + Nginx é o padrão de produção.

## Dependências e cópia entre estágios

```dockerfile
FROM composer:2 AS vendor
WORKDIR /app
COPY composer.json composer.lock ./
RUN composer install --no-dev --no-scripts --no-autoloader --prefer-dist
COPY . .
RUN composer dump-autoload --optimize --no-dev
```

```dockerfile
COPY --from=vendor /app/vendor ./vendor
```

`--no-dev` mantém PHPUnit e afins fora da imagem. O `dump-autoload --optimize` só depois de
copiar o código, porque ele precisa varrer as classes.

## Extensões PHP

Este é o ponto que mais quebra em PHP: as extensões **não** vêm na imagem base.

```dockerfile
RUN docker-php-ext-install pdo pdo_pgsql opcache
```

Para extensões com dependência de sistema, instale os headers, compile e remova os headers na
mesma camada:

```dockerfile
RUN apk add --no-cache --virtual .build-deps postgresql-dev \
    && docker-php-ext-install pdo_pgsql \
    && apk del .build-deps \
    && apk add --no-cache libpq
```

O `--virtual .build-deps` permite remover o toolchain sem deixar rastro na camada. Note que a
biblioteca de runtime (`libpq`) precisa ficar.

Leia o `composer.json` para descobrir quais extensões o projeto exige — elas ficam declaradas
como `"ext-pdo": "*"` na seção `require`.

## OPcache

```dockerfile
RUN docker-php-ext-install opcache
COPY docker/opcache.ini /usr/local/etc/php/conf.d/
```

```ini
opcache.enable=1
opcache.validate_timestamps=0
opcache.max_accelerated_files=20000
```

`validate_timestamps=0` é o ganho real de performance em imagem imutável: o PHP para de
verificar mtime dos arquivos a cada request. Só use porque o código nunca muda dentro da imagem.

## Usuário não-root

A imagem oficial já traz `www-data`:

```dockerfile
USER www-data
```

Diretórios com escrita (cache, logs, uploads) precisam de dono correto:
`COPY --chown=www-data:www-data`.

## HEALTHCHECK

```dockerfile
HEALTHCHECK --interval=10s --timeout=5s --start-period=20s --retries=5 \
    CMD php -r "exit(@file_get_contents('http://127.0.0.1:8000/health') !== false ? 0 : 1);"
```

Em FPM não há HTTP: o healthcheck do container PHP deve sondar o próprio FPM
(`cgi-fcgi -bind -connect 127.0.0.1:9000`) e o HTTP fica no healthcheck do Nginx.

## .dockerignore

```
.git
.gitignore
vendor/
node_modules
.env
.env.*
storage/logs/*
storage/framework/cache/*
tests/
phpunit.xml
Dockerfile
.dockerignore
docker-compose.yml
*.md
.idea
.vscode
```

`vendor/` é obrigatório: o vendor instalado no host tem paths absolutos no autoloader e
sobrescreveria o gerado na imagem.

## Exemplo (CLI, sem Nginx)

```dockerfile
FROM composer:2 AS vendor
WORKDIR /app
COPY composer.json composer.lock ./
RUN composer install --no-dev --no-scripts --no-autoloader --prefer-dist
COPY . .
RUN composer dump-autoload --optimize --no-dev

FROM php:8.3-cli-alpine
RUN apk add --no-cache --virtual .build-deps postgresql-dev \
    && docker-php-ext-install pdo pdo_pgsql opcache \
    && apk del .build-deps \
    && apk add --no-cache libpq
WORKDIR /app
COPY --from=vendor --chown=www-data:www-data /app ./
USER www-data
EXPOSE 8000
CMD ["php", "-S", "0.0.0.0:8000", "-t", "public"]
```

O servidor embutido do PHP (`php -S`) é single-threaded e **não** serve para produção — está
aqui só para o caso de a aplicação ser uma API de desenvolvimento. Em produção, use FPM+Nginx,
FrankenPHP ou RoadRunner.
