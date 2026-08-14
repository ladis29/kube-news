## Context

Ver `proposal.md` — Why. O que importa aqui é que a implementação já existe no working tree e as
decisões abaixo **já foram tomadas** durante a entrega; este documento as registra para que a spec
tenha um "como" auditável e para que a próxima mudança saiba o que não pode ser trocado sem pensar.

Restrições que moldam tudo o que segue:

- A aplicação é Express + Sequelize, e `src/models/post.js` chama `sync({alter: true})` a cada
  subida — não há migrations. Schema recriado é comportamento aceito, não bug.
- Os manifestos são aplicados com `kubectl apply` puro, sem Helm nem Kustomize. Não há motor de
  template para calcular nada em tempo de aplicação.
- Não existem testes nem linter no projeto (`npm test` é o stub do `npm init` e sai com código 1).
  Toda validação é de ponta a ponta.
- O ambiente é laboratório didático de custo próprio: cada recurso ligado é dinheiro do autor.

## Goals / Non-Goals

**Goals:**

- Registrar as decisões arquiteturais que os PRDs deliberadamente empurraram para fora deles.
- Definir como cada requisito da spec é verificado, dado que não há suíte de testes.
- Fechar as duas lacunas com o menor artefato possível.

**Non-Goals:**

- Rediscutir as decisões já entregues e validadas — este documento as descreve, não as revisa.
- Introduzir ferramenta de template, de teste ou de CI para viabilizar a verificação.

## Decisions

### `initContainer` para esperar o banco, `startupProbe` para o boot lento

Os dois existem no `k8s/kube-news.yaml` e resolvem problemas diferentes. Um processo que **morre**
quando o banco não responde não é coberto por probe alguma — a probe só age sobre um processo que
está de pé. Um processo que **demora** a subir é exatamente o caso da `startupProbe`.

Com `DB_BOOT_RETRY` ligado a aplicação não morre mais, mas esperar dentro do container da aplicação
deixaria o pod `Running`/`NotReady` durante todo o rollout, poluindo o diagnóstico. O
`initContainer` com `pg_isready` mantém o pod em `Init:` — estado que diz a verdade sobre o que
está acontecendo.

*Alternativa descartada:* só `startupProbe` com `failureThreshold` alto. Não cobre o boot que morre
e mistura duas causas no mesmo sintoma.

### Readiness consulta o banco ao vivo, não uma flag em memória

`src/models/post.js` expõe `isDatabaseReady()`, que chama `seque.authenticate()` a cada requisição
de `/ready`. Uma flag definida no boot mentiria: o banco pode cair depois de uma conexão
bem-sucedida, e é justamente esse o caso que a readiness precisa detectar.

`/health` (liveness) permanece sem tocar no banco. Se tocasse, um banco lento passaria a matar e
reiniciar réplicas — o que não conserta banco lento e multiplica o problema.

*Custo aceito:* uma consulta ao banco a cada ciclo de readiness, por réplica. Com
`periodSeconds: 5` e 2 réplicas é ruído.

### Backoff exponencial com teto de 30s e tentativas infinitas

`initDatabase()` dobra o intervalo até 30s e nunca desiste. Desistir é decisão do orquestrador:
localmente o `restart: unless-stopped` do compose decide, no cluster o `initContainer` e as probes
decidem. Uma aplicação que se mata por conta própria tira essa decisão de quem tem contexto para
tomá-la.

`DB_BOOT_RETRY=false` faz o `throw` original voltar a virar unhandled rejection e derrubar o
processo — o Problema 5 do runbook, preservado como material didático em vez de apagado.

### `checksum/config` no pod template, recalculado à mão

Sem Helm ou Kustomize não há como derivar o hash do ConfigMap automaticamente. A annotation
`checksum/config` carrega o sha256 do bloco de config do próprio arquivo, e o comando para
recalculá-la está no comentário ao lado. É manual e por isso falível, mas a alternativa — nenhuma
annotation — significa réplicas rodando com o valor antigo sem nenhum aviso.

*Alternativa descartada:* adotar Kustomize com `configMapGenerator`. Resolveria o hash de graça,
mas introduziria uma camada de template no material justamente onde a proposta pedagógica é ler
YAML puro.

### Credencial fora do manifesto, com modelo versionado não aplicável

`k8s/secret.example.yaml` documenta o formato e **não** é aplicado. O Secret real nasce de
`kubectl create secret`. Se o Secret vivesse no manifesto principal, todo `kubectl apply` de rotina
o sobrescreveria com o placeholder — e a quebra só apareceria no reinício seguinte, longe da causa.
É o Problema 4 do runbook e o modo de falha mais caro do material.

### Backend S3 com lock nativo, bucket criado por bootstrap CLI

`terraform/environments/dev/backend.tf` usa `use_lockfile`, dispensando a tabela DynamoDB que o
backend exigia antes — um recurso a menos para criar e pagar. O bucket precisa existir antes do
primeiro `init` (ovo e galinha do backend remoto), então é criado por CLI, com versionamento
ligado, e o procedimento está documentado no cabeçalho do próprio `backend.tf`, onde quem precisa
dele vai olhar.

### ECR fora do Terraform

O registro guarda as imagens e precisa sobreviver à destruição do cluster; se estivesse no state,
`terraform destroy` levaria as imagens junto. Ciclo de vida próprio: criado em
`docs/runbook-deploy.md` §2.3 com `--image-tag-mutability IMMUTABLE`, e apagado na etapa 4 de
`scripts/destruir-tudo.sh`, com `--manter-ecr` para preservá-lo.

`IMMUTABLE` é o que torna o rollback uma promessa real: sem ele, `vNN` poderia ser sobrescrita e
`rollout undo` voltaria para o mesmo binário.

### Divergência intencional de persistência entre local e cluster

`docker-compose.yml` dá volume ao Postgres; `k8s/kube-news.yaml` não. Localmente, perder o post que
se acabou de criar atrapalha o aprendizado. No cluster, a perda **é** a aula sobre estado em
containers — o Problema 10 do runbook. A divergência é conteúdo, e está comentada nos dois
arquivos.

### Verificação de convenções por script de shell, não por ferramenta de política

A lacuna 2 pede "verificação automatizada". `tflint` com regra customizada ou `conftest`/OPA
resolveriam, mas ambos adicionam uma dependência de instalação a um repositório cujo público-alvo é
quem está aprendendo containers. Um script de shell somente-leitura, no estilo de
`scripts/destruir-tudo.sh --verificar`, cobre as duas regras que o PRD 002 nomeia — origem dos
módulos e ausência de workspaces — sem nada para instalar.

### `docker buildx build --platform linux/amd64` como comando padrão

Os nós são `t3.medium`, ou seja, amd64. Construir em uma máquina Apple Silicon produz uma imagem
arm64 que sobe localmente e falha no cluster com `exec format error` — o Problema 9. Hoje o
`--platform` só aparece na remediação desse problema, o que significa que o caminho padrão do
runbook leva ao erro antes de levar à correção. Fixar a arquitetura no comando principal inverte
isso; o Problema 9 permanece como explicação da causa para quem já tropeçou.

## Risks / Trade-offs

- **`checksum/config` recalculado à mão pode ser esquecido** → o comando de recálculo está no
  comentário imediatamente acima da annotation, e a verificação do valor entra nas tasks.
- **A verificação de ponta a ponta do deploy exige cluster ligado, e cluster custa** → as
  verificações de containerização e as de inspeção estática rodam sem custo e cobrem a maior parte
  dos requisitos; só os cenários de tráfego e de tipo de balanceador exigem o cluster de pé, e
  devem ser agrupados em uma única janela, seguida de `./scripts/destruir-tudo.sh`.
- **Consumo declarado nos manifestos é ponto de partida, não medição** → os valores foram
  escolhidos por ordem de grandeza para Express + Sequelize; a calibração com `kubectl top pod`
  fica registrada como pendência de operação, não desta change.
- **O script de convenções cobre só as duas regras nomeadas pelo PRD 002** → é deliberado; ele não
  é um validador geral de Terraform e não deve virar um, sob pena de falso positivo espantar o uso.
- **Alterar os comandos de build no runbook toca a fonte de verdade do deploy** → a mudança é
  restrita aos passos de construção; o texto do Problema 9 permanece, agora como causa explicada em
  vez de correção a descobrir.

## Migration Plan

Não há migração: nenhum comportamento em execução muda. A change verifica o que existe e adiciona
um script e um ajuste de documentação. Reversão é `git revert` das duas alterações.
