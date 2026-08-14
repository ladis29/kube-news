# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Visão geral

Portal de notícias em Node/Express usado como material didático de containers e Kubernetes.
Todo o código da aplicação vive em `src/`. O valor do repositório está tanto na app quanto no
ciclo de deploy documentado em `docs/runbook-deploy.md`.

Documentação, comentários de script e mensagens de commit são em **português**.

## Comandos

```bash
cd src && npm install     # package.json fica em src/, não na raiz
cd src && npm start       # http://localhost:8080 (porta fixa em src/server.js)
```

- A app precisa de um **Postgres alcançável antes de subir** — sem ele o processo morre no
  boot (ver arquitetura).
- `npm start` deve rodar de dentro de `src/`: os estáticos são servidos por
  `express.static('static')`, caminho relativo ao cwd.
- **Não há testes nem linter.** `npm test` é o stub do `npm init` e sai com código 1 — não use
  como verificação. A validação é end-to-end (ver "Verificação").
- Popular dados: `POST /api/post` com `{"artigos":[{title, resumo, description}]}`. Payload de
  exemplo em `popula-dados.http`.

## Configuração

Toda por variável de ambiente, lidas em `src/models/post.js`, com defaults locais embutidos:
`DB_DATABASE`, `DB_USERNAME`, `DB_PASSWORD`, `DB_HOST`, `DB_PORT`, `DB_SSL_REQUIRE`.

## Arquitetura

**A ordem dos middlewares em `src/server.js` é semântica, não estilo.** A cadeia é
`countRequests` (`src/middleware.js`) → `express-prom-bundle` → `config.middlewares.healthMid`
(`src/system-life.js`) → rotas. Como `healthMid` entra **antes** das rotas, um `PUT /unhealth`
passa a devolver 500 em *toda* requisição da app. Inserir middleware no lugar errado muda o
comportamento de caos e o que é contabilizado nas métricas.

**`src/system-life.js` é o contrato com o Kubernetes.** Expõe `/health` (liveness, devolve o
hostname do pod), `/ready` (readiness), `/metrics` (Prometheus) e os endpoints de caos
`PUT /unhealth` e `PUT /unreadyfor/:seconds`. São a razão de o projeto existir — mudar essas
rotas quebra as probes dos manifestos.

**`src/models/post.js` derruba o processo se o banco não estiver de pé.** `initDatabase()`
chama `seque.sync({alter: true})` sem `.catch()`; no Node 20 a promise rejeitada mata o
processo. É a causa do `CrashLoopBackOff` documentado (Problema 5 do runbook) e o motivo de o
manifesto usar `initContainer` em vez de `startupProbe` — boot lento é `startupProbe`, boot que
morre é `initContainer`. Também significa schema recriado a cada subida, sem migrations.

Modelo único `Post` (`title`, `summary`, `content`, `publishDate`). A validação de tamanho dos
campos está no handler `POST /post` do `server.js`, não no modelo — mexer em limites exige
tocar os dois lados. Views EJS em `src/views/`.

## Estrutura de diretórios

```
src/           código da aplicação (models/, views/, static/) — package.json mora aqui
scripts/       automação operacional (registrar-hosts.sh, destruir-tudo.sh)
docs/          runbook de deploy e análises geradas (*.html)
docs/prds/     documentos de PRD (product requirements) — um arquivo por iniciativa
k8s/           manifestos Kubernetes (kube-news.yaml, secret.example.yaml)
terraform/     infraestrutura: modules/ próprios + environments/dev/ (uma pasta por ambiente)
.claude/skills/ skills do projeto (ver seção abaixo)
```

`docs/prds/`, `k8s/` e `terraform/` ainda não existem no working tree — são os caminhos
canônicos, a serem criados quando o conteúdo correspondente for escrito. Não invente
alternativas (`infra/`, `manifests/`, `deploy/`): o runbook e `scripts/destruir-tudo.sh` já
apontam para `k8s/kube-news.yaml` e `terraform/environments/dev/`.

## Infra: o que existe e o que foi removido de propósito

Presentes: `docs/runbook-deploy.md`, `scripts/registrar-hosts.sh`, `scripts/destruir-tudo.sh`,
análises em `docs/*.html`.

**Ausentes por decisão** (apagados nos commits `41f5626` e `d90f278`, "Restarting"):
`terraform/`, `k8s/`, `src/Dockerfile`, `src/.dockerignore`, `docker-compose.yml`. O runbook e
os scripts ainda apontam para esses caminhos — isso é esperado, não é bug. Ao recriá-los,
mantenha os caminhos que `docs/runbook-deploy.md` e `scripts/destruir-tudo.sh` esperam:
`terraform/environments/dev/`, `k8s/kube-news.yaml`, `src/Dockerfile` (contexto de build `src/`).

`docs/runbook-deploy.md` é a fonte de verdade do deploy em EKS e registra 13 modos de falha
reais (Classic LB provisionado no lugar de NLB; `kubectl apply` sobrescrevendo o Secret do
banco; `DependencyViolation` no `terraform destroy` por causa das ENIs do balanceador).
**Consulte antes de mexer em deploy** e atualize quando um passo mudar.

`.mcp.json` registra o MCP server `kubernetes` — prefira essas ferramentas a `kubectl` solto
para inspecionar o cluster.

## Skills do projeto

`.claude/skills/` traz `dockerizar`, `manifestos-k8s`, `terraform` e `gerar-commit`, com as
convenções do time (módulos Terraform próprios e ambientes por pasta — nunca workspaces; probes
com propósitos distintos e tag de imagem fixa — nunca `latest`; validar o container subindo de
verdade antes de entregar). Elas cobrem exatamente os artefatos removidos acima: qualquer
recriação de infra passa por elas em vez de improviso.

## Convenções operacionais

- **Nunca versionar Secret real.** `k8s/secret.example.yaml` é modelo e não é aplicado; o
  Secret vai por `kubectl create secret` (Problema 4 do runbook — `apply` reescreve o
  placeholder e a quebra só aparece no restart seguinte).
- **Teardown sempre por `./scripts/destruir-tudo.sh`.** A ordem (Kubernetes antes do Terraform)
  é o que evita balanceador órfão sendo cobrado. `--dry-run` e `--verificar` são read-only.
- Tag de imagem no padrão `vNN`, repositório ECR `IMMUTABLE` — toda mudança de código exige tag
  nova, e o `k8s/kube-news.yaml` precisa ser atualizado em dois lugares (`image:` e a label
  `app.kubernetes.io/version`).

## Verificação

Com um Postgres acessível:

```bash
cd src && npm start
curl -s localhost:8080/health   # {"state":"up","machine":"<host>"}
curl -s localhost:8080/ready    # Ok
curl -s -o /dev/null -w '%{http_code}\n' localhost:8080/metrics

curl -s -X POST localhost:8080/api/post -H 'Content-Type: application/json' \
  -d '{"artigos":[{"title":"Teste","resumo":"validacao","description":"conteudo"}]}'
curl -s localhost:8080/ | grep -c Teste   # precisa retornar 1
```

Para conferir a cadeia de middleware: `curl -X PUT localhost:8080/unhealth` e então `GET /`
deve passar a devolver 500. Reiniciar o processo restaura o estado.
