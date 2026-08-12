# Python

> **Status: validado.** Os padrões abaixo foram buildados, subidos e testados de ponta a ponta
> em eval com Flask + psycopg2 + PostgreSQL.

## Imagens base

`python:<versão>-slim` nos dois estágios. Evite `-alpine` em Python: o musl não tem wheels
pré-compiladas no PyPI, então pacotes como `psycopg2`, `cryptography` e `numpy` passam a
compilar do zero — build minutos mais lento e imagem final às vezes maior que a slim.

```dockerfile
FROM python:3.12-slim AS builder
FROM python:3.12-slim AS runtime
```

Se o projeto não declara versão (sem `.python-version`, `python_requires` ou `pyproject.toml`),
escolha uma estável compatível com as libs fixadas e **registre a escolha no relatório**.

## Dependências e cópia entre estágios: a venv

O truque que torna o multi-stage viável em Python é instalar numa virtualenv em caminho fixo e
copiar a venv inteira para o runtime:

```dockerfile
# builder
ENV PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PIP_NO_CACHE_DIR=1
WORKDIR /app
COPY requirements.txt ./
RUN python -m venv /opt/venv \
    && /opt/venv/bin/pip install --no-cache-dir -r requirements.txt
```

```dockerfile
# runtime
COPY --from=builder /opt/venv /opt/venv
```

A venv é ativada **só pelo PATH** — não existe `source activate` em Dockerfile que persista
entre instruções:

```dockerfile
ENV PATH="/opt/venv/bin:$PATH"
```

Isso mantém fora da imagem final tudo que o pip precisou para construir (headers, compilador,
caches). Se alguma dependência exigir toolchain de compilação, instale-a **apenas no builder**:

```dockerfile
RUN apt-get update && apt-get install -y --no-install-recommends gcc libpq-dev \
    && rm -rf /var/lib/apt/lists/*
```

Poetry/uv: gere um `requirements.txt` no builder (`poetry export -f requirements.txt --without
dev`) e siga o mesmo fluxo, ou use `uv sync --no-dev` apontando para `/opt/venv`.

## Usuário não-root

```dockerfile
RUN groupadd --system app && useradd --system --gid app --home-dir /app app
WORKDIR /app
COPY --chown=app:app . .
USER app
```

Criar o usuário antes do `COPY` e usar `--chown` no próprio COPY evita uma camada extra de
`chown -R`, que duplicaria o tamanho do código na imagem.

## HEALTHCHECK sem curl

A imagem slim não tem `curl`. Use a stdlib:

```dockerfile
HEALTHCHECK --interval=10s --timeout=5s --start-period=10s --retries=5 \
    CMD python -c "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:5000/healthz', timeout=3).status == 200 else 1)"
```

Repare no `timeout=3` **dentro** do `urlopen`, menor que o `--timeout=5s` do Docker: a sonda se
aborta sozinha antes de o Docker matá-la, o que dá um exit code limpo em vez de um kill.

## Env vars

```dockerfile
ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1
```

`PYTHONUNBUFFERED` é o mais importante: sem ele o stdout fica em buffer e os logs da aplicação
não aparecem em `docker compose logs` até o buffer encher — o que faz o container parecer travado.
`PYTHONDONTWRITEBYTECODE` evita `.pyc` órfãos numa imagem que é imutável mesmo.

## Servidor de produção

O servidor embutido dos frameworks (`app.run()` do Flask, `runserver` do Django) é single-threaded
e não aguenta produção. Se o projeto já tem `gunicorn`/`uvicorn` nas dependências, use-o:

```dockerfile
CMD ["gunicorn", "--bind", "0.0.0.0:5000", "--workers", "2", "--access-logfile", "-", "app:app"]
```

`--access-logfile -` manda o log de acesso para stdout, o que faz as batidas do healthcheck
aparecerem em `docker compose logs` — prova visível de que a sonda está mesmo rodando.

ASGI (FastAPI, Starlette): `CMD ["uvicorn", "app:app", "--host", "0.0.0.0", "--port", "8000"]`.

## .dockerignore

```
.git
.gitignore
__pycache__/
*.py[cod]
*.egg-info/
.venv/
venv/
env/
.env
.env.*
.pytest_cache/
.mypy_cache/
.ruff_cache/
.vscode/
.idea/
*.md
Dockerfile
.dockerignore
```

## Pitfall específico: init em nível de módulo

Código que conecta no banco durante o import (`init_db()` no corpo do módulo, e não dentro de
`if __name__ == "__main__"`) executa quando o gunicorn carrega a aplicação. Isso significa que a
aplicação **quebra no boot** se o banco ainda não aceita conexão — `depends_on` simples não
resolve, porque ele só ordena o start. É obrigatório `condition: service_healthy`.

## Exemplo completo

```dockerfile
FROM python:3.12-slim AS builder
ENV PIP_DISABLE_PIP_VERSION_CHECK=1 PIP_NO_CACHE_DIR=1
WORKDIR /app
COPY requirements.txt ./
RUN python -m venv /opt/venv \
    && /opt/venv/bin/pip install --no-cache-dir -r requirements.txt

FROM python:3.12-slim AS runtime
ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PATH="/opt/venv/bin:$PATH"
RUN groupadd --system app && useradd --system --gid app --home-dir /app app
WORKDIR /app
COPY --from=builder /opt/venv /opt/venv
COPY --chown=app:app . .
USER app
EXPOSE 5000
HEALTHCHECK --interval=10s --timeout=5s --start-period=10s --retries=5 \
    CMD python -c "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:5000/healthz', timeout=3).status == 200 else 1)"
CMD ["gunicorn", "--bind", "0.0.0.0:5000", "--workers", "2", "--access-logfile", "-", "app:app"]
```
