---
name: dockerizar
description: Investiga o stack de qualquer projeto (Node, Python, Go, Java, Ruby, PHP, .NET) e seus serviços de dependência (banco, cache, fila), gera Dockerfile, .dockerignore e docker-compose.yml, e então builda, sobe e valida a aplicação de ponta a ponta nos containers antes de entregar. Use ao pedir para containerizar, dockerizar, criar Dockerfile ou docker-compose, adicionar suporte a Docker, ou validar se a aplicação sobe corretamente em containers — mesmo que só um desses arquivos seja mencionado.
---

# Dockerizar

Containerizar não é gerar arquivos: é provar que a aplicação **roda** no container. Entregar
um Dockerfile que nunca foi buildado, ou um compose que nunca subiu, é trabalho incompleto.

O fluxo é sempre o mesmo — investigar, gerar, buildar, subir, validar, limpar. O que muda por
stack são os detalhes, e eles ficam nos `references/`.

## 1. Investigar

Nunca escreva um Dockerfile antes de responder estas perguntas lendo o código:

- **Qual o runtime e o gerenciador de pacotes?** Descubra pelo manifesto presente (tabela abaixo).
- **Qual a versão do runtime?** Procure onde o projeto já declara: campo `engines`, `.nvmrc`,
  `python_requires`, a diretiva `go`, `.tool-versions`, `<TargetFramework>`. Use a versão
  declarada — não chute uma versão "atual" quando o projeto já disse qual precisa.
- **Qual o entrypoint e a porta?** Leia o arquivo de entrada de verdade e o script de start do
  manifesto. A porta vem do código ou de uma env var, não de um default presumido.
- **Onde é o contexto de build?** O manifesto pode estar na raiz ou em um subdiretório
  (`src/`, `backend/`, `api/`). Dockerfile e `.dockerignore` vão nesse diretório, e o
  `build.context` do compose aponta para ele. Verifique antes de assumir a raiz.
- **De quais serviços externos a aplicação depende?** Procure clientes no manifesto (`pg`,
  `mysql2`, `mongoose`, `redis`, `psycopg2`, `sqlalchemy`, `amqp`) e leia **como são
  configurados**: nomes das env vars, host/porta/credenciais default lidos no código. Esses
  viram serviços no compose, e esses nomes de env var precisam bater exatamente.
- **A aplicação expõe health check?** Procure rotas tipo `/health`, `/healthz`, `/ready`,
  `/ping`. Se existir, use no `HEALTHCHECK` e na validação. Se não existir, não invente uma.
- **Já existem artefatos Docker?** Se houver, entenda e evolua o que está lá em vez de
  sobrescrever às cegas.

### Qual reference ler

Leia **apenas** o(s) arquivo(s) relevante(s) — é o que mantém o contexto enxuto.

| Manifesto encontrado | Leia |
|---|---|
| `package.json` | `references/node.md` |
| `requirements.txt`, `pyproject.toml`, `poetry.lock` | `references/python.md` |
| `go.mod` | `references/go.md` |
| `pom.xml`, `build.gradle` | `references/java.md` |
| `Gemfile` | `references/ruby.md` |
| `composer.json` | `references/php.md` |
| `*.csproj`, `*.sln` | `references/dotnet.md` |
| qualquer dependência externa detectada | `references/servicos-dependencia.md` |

## 2. Gerar os artefatos

Os princípios abaixo valem em qualquer linguagem; o reference do stack traz as linhas exatas.

**Dockerfile**

- **Multi-stage**: um estágio instala dependências (e compila, se a linguagem exigir) e o
  estágio final copia só o que roda em produção. Nunca leve toolchain de build ou dependência
  de desenvolvimento para a imagem final.
- **Imagem base mínima e fixada** numa versão compatível com o runtime do projeto.
- **Cache de camadas**: copie manifesto + lockfile e instale as dependências **antes** de copiar
  o código, para que mudança de código não invalide o cache de dependências.
- **Instale só dependências de produção** com o comando reprodutível do gerenciador.
- **Usuário não-root** no estágio final.
- **`EXPOSE`** a porta real e **`CMD`** em exec form, invocando o runtime diretamente.
- **`HEALTHCHECK`** no endpoint de saúde real, se existir. Imagens slim/alpine geralmente não
  têm `curl` — sonde com o runtime da própria linguagem (veja o reference).

Os exemplos dos `references/` são material de consulta, não template de formatação: copie as
técnicas, não o estilo. O artefato que você entrega é lido por gente, então abra o Dockerfile
com `# syntax=docker/dockerfile:1` e mantenha comentários curtos nas linhas não óbvias
(por que o manifesto vem antes do código, por que o binário é estático). Um Dockerfile correto
que ninguém entende vira um Dockerfile que ninguém consegue manter.

**.dockerignore** — no mesmo diretório do Dockerfile (o contexto de build da etapa 1, nem sempre
a raiz). Ignore diretórios de dependência, metadados de VCS, arquivos de env/segredo (`.env*`),
docs e diretórios de editor. Sem isso o contexto fica enorme e segredos podem vazar para a imagem.

**docker-compose.yml**

- Serviço da aplicação com `build.context` correto, portas mapeadas e env vars **exatamente**
  com os nomes que o código lê (etapa 1), apontando para o nome do serviço no compose
  (ex.: `DB_HOST: db`), nunca `localhost`.
- Um serviço para cada dependência detectada — e **nenhum a mais**. Inventar um banco que a
  aplicação não usa é erro, assim como criar volume decorativo para app sem estado.
- Não fixe `container_name:` nem `image:` com tag genérica. Deixe o compose nomear por projeto:
  nomes fixos colidem com outros stacks na mesma máquina e podem fazer você validar o
  container errado.
- Serviços com estado ganham volume nomeado, `healthcheck` real, e a aplicação usa `depends_on`
  com `condition: service_healthy`. Container "iniciado" não significa "pronto para aceitar
  conexão" — sem isso a aplicação sobe antes do banco e entra em crash-loop.

## 3. Buildar, subir e validar

Esta é a etapa que prova o trabalho. Não pare em "buildou":

1. `docker compose build` — tem que terminar sem erro.
2. `docker compose up -d` e `docker compose ps` — todos os serviços precisam chegar a `healthy`
   (ou `running` estável, se não houver healthcheck).
3. `docker compose logs <app>` — confirme que a aplicação **conectou nas dependências** (log de
   migration, sync de schema, conexão estabelecida), não só que o processo subiu.
4. **Exercite funcionalidade real**, não só "a porta responde": bata nos endpoints de saúde e
   depois rode pelo menos um fluxo de verdade — criar um registro pela API/rota real e ler de
   volta, confirmando que o dado persistiu.
5. **Teste persistência**, se houver serviço com estado: reinicie o container da aplicação e
   confirme que os dados continuam lá. Isso pega o erro comum de estado morando no container em
   vez do volume. Se a aplicação guarda estado em memória por design, registre isso como
   limitação da aplicação — não mascare com um volume que não resolve nada.
6. **Limpe**: `docker compose down` e remova volumes criados só para o teste, para não deixar
   containers, redes e volumes órfãos na máquina.

Se algum passo falhar, corrija a causa raiz (env var errada, contexto de build errado, porta
errada, healthcheck errado) e repita a partir do build. Não entregue arquivo que não passou
por essa sequência.

## 4. Relatar

Resuma o que foi criado e — separadamente — o que foi **de fato validado**: build ok, serviços
healthy, quais endpoints e fluxos foram exercitados, se a persistência foi confirmada. O
usuário precisa conseguir distinguir "gerado" de "comprovadamente funcionando".
