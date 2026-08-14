## 1. Verificação estática do baseline (sem custo, sem nada de pé)

Confirma contra os arquivos do repositório os requisitos que não precisam de execução. Vários já
foram conferidos durante o planejamento e entram aqui como confirmação registrada.

- [x] 1.1 `k8s/kube-news.yaml`: todo objeto declara `namespace: kube-news` — Namespace, ConfigMap,
      os dois Deployments e os dois Services
- [x] 1.2 `k8s/kube-news.yaml`: todo container declara `resources.requests` e `resources.limits`,
      inclusive o `initContainer` que espera o banco
- [x] 1.3 `k8s/kube-news.yaml`: `app.kubernetes.io/version` aparece nas labels dos objetos e do pod
      template, e **não** aparece em nenhum `selector.matchLabels` nem no `selector` dos Services
- [x] 1.4 `k8s/kube-news.yaml`: as três verificações do portal apontam para alvos coerentes —
      `startupProbe` e `livenessProbe` em `/health` (sem banco), `readinessProbe` em `/ready` (com
      banco), a readiness mais frequente e mais agressiva que a liveness
- [x] 1.5 `k8s/kube-news.yaml`: o Service do portal declara
      `service.beta.kubernetes.io/aws-load-balancer-type: "nlb"` e `type: LoadBalancer`; o Service
      do Postgres não é `LoadBalancer` nem `NodePort`
- [x] 1.6 `k8s/kube-news.yaml`: nenhuma referência de imagem usa tag móvel; a `image:` do portal
      aponta para o ECR com tag `vNN` e bate com a label `app.kubernetes.io/version`
- [x] 1.7 `k8s/kube-news.yaml`: o pod template do portal carrega a annotation `checksum/config`, e o
      valor bate com o hash recalculado pelo comando documentado no comentário ao lado
- [x] 1.8 `k8s/kube-news.yaml` não contém nenhum objeto `kind: Secret`; `k8s/secret.example.yaml`
      existe e está marcado como modelo não aplicável
- [x] 1.9 `terraform/modules/eks/variables.tf`: `public_access_cidrs` não tem `default` e possui as
      duas validações — lista não vazia e recusa de `0.0.0.0/0`
- [x] 1.10 `terraform/environments/dev/terraform.tfvars` (versionado) não contém
      `public_access_cidrs`, e `local.auto.tfvars.example` existe como modelo; `.gitignore` ignora
      `local.auto.tfvars`
- [x] 1.11 `terraform/environments/dev/main.tf` apenas compõe módulos locais; nenhum recurso é
      declarado diretamente no ambiente
- [x] 1.12 `terraform/environments/dev/backend.tf` documenta o bootstrap do bucket com
      versionamento ligado, e usa `use_lockfile`
- [x] 1.13 `src/Dockerfile`: estágio de execução sem ferramentas de build, `npm ci --omit=dev`,
      `USER node`, `HEALTHCHECK` declarado, `CMD` em exec form chamando `node` diretamente (nunca
      `npm start`), e `WORKDIR` coerente com `express.static('static')`
- [x] 1.14 `src/.dockerignore` exclui `node_modules` do contexto de build
- [x] 1.15 `docker-compose.yml`: volume nomeado no banco, porta do banco não publicada no
      hospedeiro, `depends_on` com `condition: service_healthy`, e nenhum serviço além de app e
      banco
- [x] 1.16 `scripts/destruir-tudo.sh`: `--verificar` e `--dry-run` são somente leitura, a ordem é
      Kubernetes antes do Terraform, e o ECR sai em etapa própria com `--manter-ecr` disponível

## 2. Fechar a lacuna de arquitetura de build

- [x] 2.1 Em `docs/runbook-deploy.md`, trocar o `docker build` do passo 2.2 por
      `docker buildx build --platform linux/amd64 ... --load`, explicando em uma linha que os nós
      são amd64
- [x] 2.2 Aplicar a mesma troca no comando de build do procedimento de publicação de nova versão
      (seção do Problema 8 / "publicar uma nova versão")
- [x] 2.3 Ajustar o texto do Problema 9 para permanecer como explicação da causa
      (`exec format error` em máquina arm64), já que o comando padrão passa a prevenir o erro
- [x] 2.4 Confirmar que nenhum outro `docker build` sem `--platform` restou no runbook

## 3. Fechar a lacuna de verificação automatizada de convenções

- [x] 3.1 Criar `scripts/verificar-convencoes-tf.sh`, somente leitura, mensagens em português, no
      estilo de `scripts/destruir-tudo.sh --verificar`, com saída por regra e código de saída
      diferente de zero em caso de violação
- [x] 3.2 Regra: todo `source =` sob `terraform/environments/**` aponta para um caminho local de
      `../../modules/`; nenhum aponta para registry, Git ou URL
- [x] 3.3 Regra: nenhum arquivo `.tf` ou script usa `terraform workspace` ou `terraform.workspace`
- [x] 3.4 Executar o script contra o repositório e confirmar que ele passa
- [x] 3.5 Confirmar que ele falha como esperado, introduzindo temporariamente uma violação de cada
      regra e desfazendo em seguida
- [x] 3.6 Referenciar o script em `docs/runbook-deploy.md`, junto do procedimento de
      provisionamento

## 4. Verificação de ponta a ponta local (Docker, sem custo de nuvem)

- [x] 4.1 `docker compose up -d` a partir da raiz: app e banco atingem estado saudável
- [x] 4.2 `POST /api/post` cria um artigo e ele aparece listado em `GET /`
- [x] 4.3 Um arquivo de CSS e uma imagem de `static/` são servidos com sucesso — a falha silenciosa
      do `WORKDIR`
- [x] 4.4 `docker compose restart db` (sem `-v`): o artigo criado continua listado
- [x] 4.5 Com o banco parado, `/health` continua 200 e `/ready` passa a 500; o container da app não
      é reiniciado
- [x] 4.6 Com o banco de volta, `/ready` volta a 200 sozinho
- [x] 4.7 Subir só a app, sem o banco: os logs mostram tentativas com intervalo crescente e a
      conexão se estabelece quando o banco sobe
- [x] 4.8 Subir com `DB_BOOT_RETRY=false` e sem banco: o processo encerra no boot
- [x] 4.9 `docker compose stop app`: o container encerra imediatamente, sem consumir o tempo limite
- [x] 4.10 Confirmar que o processo dentro do container roda como `node`, não como root
- [x] 4.11 Construir com `--platform linux/amd64` conforme o passo 2.1 e confirmar a arquitetura da
      imagem resultante

## 5. Verificação de provisionamento (custo apenas de pré-visualização)

- [x] 5.1 `terraform init` e `terraform plan` em `terraform/environments/dev/` com
      `local.auto.tfvars` preenchido: a pré-visualização lista o ambiente e não altera nada
      → `Plan: 22 to add, 0 to change, 0 to destroy`
- [x] 5.2 `terraform plan` sem `public_access_cidrs` definido: a operação para pedindo o valor
      → `Error: No value for required variable` em `variables.tf:45`, sem `default`
- [x] 5.3 `terraform plan` com `public_access_cidrs = ["0.0.0.0/0"]`: a validação recusa com a
      mensagem esperada → "0.0.0.0/0 expõe a API do cluster para a internet inteira. Use o seu
      IP com /32.", da regra em `modules/eks/variables.tf:35`
- [x] 5.4 Na pré-visualização, confirmar duas zonas de disponibilidade, subnets privadas para os
      nós e as marcações de descoberta nas subnets públicas → `us-east-1a`/`us-east-1b`, pública
      e privada em cada uma; nodegroup em `subnet_ids_privadas` (`main.tf:43`); tags
      `kubernetes.io/cluster/kube-news-dev = shared`, `role/elb = 1`, `role/internal-elb = 1`
- [x] 5.5 `./scripts/destruir-tudo.sh --verificar` sem ambiente de pé: executa como somente leitura
      e relata a ausência de recursos → todos os nove itens `ok ... nenhum`

## 6. Verificação de deploy em cluster local (minikube)

Este é um ambiente de estudo: **nada é provisionado na AWS**. O cluster de verificação é o
minikube local, e o alvo continua sendo o `k8s/kube-news.yaml` real — o manifesto **não é
editado** para caber no ambiente local. O truque que permite isso está na 6.0b.

Quatro itens não têm equivalente em minikube (ECR `IMMUTABLE`, tipo do balanceador na conta,
teardown da conta). Eles viraram conferência estática e estão marcados com **[estático]**, com a
razão registrada na própria tarefa.

### 6.0 Preparação do cluster local

- [x] 6.0a `minikube start --cpus=2 --memory=4096` (folga sobre os ~1 GiB de `requests`: Postgres
      512Mi + 2 réplicas do portal a 256Mi) e **`kubectl config use-context minikube`**. O
      contexto ativo antes disto aponta para um EKS que não existe — aplicar sem trocar miraria o
      cluster errado. Confirmar com `kubectl config current-context`.
- [x] 6.0b Construir a imagem **com o nome completo do ECR como tag** e carregá-la no nó:
      `docker buildx build --platform linux/amd64 -t
      992382606185.dkr.ecr.us-east-1.amazonaws.com/kube-news:v01 --load src/` seguido de
      `minikube image load 992382606185.dkr.ecr.us-east-1.amazonaws.com/kube-news:v01`.
      Taguear com o endereço do ECR é deliberado: com o `imagePullPolicy: IfNotPresent` do
      manifesto, o kubelet acha a imagem local e nunca consulta o registro — é o que permite
      validar o manifesto de produção sem alterar uma linha dele.
- [x] 6.0c Endereço externo para exercitar 6.6, 6.8 e 6.13. As annotations `aws-load-balancer-*`
      ficam inertes por não haver controller — é o esperado, não uma falha.
      **Desvio registrado:** `minikube tunnel` falhou com
      `router: error adding Route: sudo: A terminal is required to authenticate` — ele precisa de
      `sudo` interativo, indisponível na sessão, e o `EXTERNAL-IP` ficou em `<pending>`.
      Rota equivalente usada: o Service `LoadBalancer` já aloca um NodePort (`32624`), alcançável
      de fora do cluster em `$(minikube ip):32624` → `192.168.49.2:32624`. O tráfego passa pelo
      mesmo Service e pelo mesmo balanceamento do kube-proxy, então 6.6/6.8/6.13 verificam o que
      deveriam; o que não foi exercitado é a atribuição do `EXTERNAL-IP`, que em AWS é trabalho do
      controller e já é coberto estaticamente pela 6.7.

### 6.1–6.14 Verificação

- [x] 6.1 **[estático]** `docs/runbook-deploy.md` §2.3 cria o repositório com
      `--image-tag-mutability IMMUTABLE`, e a §"Registry" registra que o ECR **não** é gerenciado
      pelo Terraform de propósito. Não executável: minikube não tem registro com política de tag.
- [x] 6.2 **[estático]** A recusa de republicar uma tag existente é consequência direta do
      `IMMUTABLE` conferido em 6.1; o Problema 8 do runbook documenta a mensagem e o procedimento
      de nova versão. Não executável localmente pela mesma razão.
- [x] 6.3 Criar namespace e Secret por comando próprio, antes do manifesto (runbook §2.5)
      → `namespace/kube-news created`, `secret/kube-news-db created`, ambos antes do `apply`
- [x] 6.4 `kubectl apply --dry-run=server` em `k8s/kube-news.yaml`: todos os objetos passam
      → os 6 objetos validados pelo servidor (Namespace, ConfigMap, 2 Deployments, 2 Services)
- [x] 6.5 Aplicar: todas as réplicas ficam `Ready` com `RESTARTS` em zero
      → `kube-news` 2/2 `Running`, `postgres` 1/1 `Running`, `RESTARTS 0` em todos
- [x] 6.6 Criar artigo pela API no endereço externo e confirmar que ele aparece em `/`
      → `POST /api/post` 200 e `grep -c TesteMinikube` em `GET /` retornou `1`
- [x] 6.7 **[estático]** `k8s/kube-news.yaml` declara
      `service.beta.kubernetes.io/aws-load-balancer-type: "nlb"` e `...-scheme: "internet-facing"`
      no Service do portal. Confirma a declaração, não o objeto criado: sem AWS Load Balancer
      Controller, minikube não materializa NLB nenhum. Sobrepõe-se à 1.5.
- [x] 6.8 Requisições repetidas ao endereço externo alternam entre as réplicas prontas — `/health`
      devolve o hostname do pod → 20 requisições distribuídas 11 / 9 entre as duas réplicas
- [x] 6.9 Escalar o Postgres para zero: as réplicas do portal ficam `NotReady` e `RESTARTS` não
      muda; voltar o Postgres e confirmar o retorno automático
      → com o banco a zero: `0/1 Running`, `RESTARTS 0` nas duas (liveness em `/health` mantém
      vivo, readiness em `/ready` tira do Service). Banco de volta: `1/1` sozinhas, `RESTARTS 0`
      do início ao fim — nenhum reinício em todo o ciclo de caos
- [x] 6.10 Com o Postgres fora, apagar uma réplica do portal: a nova fica em `Init:` aguardando, sem
      ciclo de reinício → pod novo em `Init:0/1` por 45s, `RESTARTS 0`, com o initContainer
      `wait-postgres` repetindo `postgres...:5432 - no response`. Confirma a escolha de
      `initContainer` em vez de `startupProbe`
- [x] 6.11 Reaplicar `k8s/kube-news.yaml` e confirmar que o Secret do banco permanece o real
      → todos os objetos `unchanged` e o `data.password` idêntico byte a byte ao de antes;
      `grep -c 'kind: Secret'` no manifesto retorna `0`. É a correção estrutural do Problema 4
- [x] 6.12 Alterar um valor do ConfigMap, recalcular `checksum/config`, aplicar e confirmar que o
      rollout acontece e as réplicas assumem o valor novo → `DB_BOOT_RETRY` `"true"`→`"false"`,
      hash recalculado pelo comando do próprio manifesto e trocado nos dois templates; rollout
      completo, ReplicaSet novo (`6c96dcd48`→`5db646b464`) e as duas réplicas com o valor novo.
      Manifesto revertido em seguida — o hash voltou ao original `3ba18b2b…`
- [x] 6.13 Confirmar que o Postgres não é alcançável de fora do cluster — o Service `postgres` é
      `ClusterIP` sem `nodePort`; a porta 5432 dá `Connection refused` a partir do host tanto pelo
      IP do nó quanto pelo ClusterIP, e responde normalmente de dentro de um pod (controle)
- [x] 6.14 **[estático]** `scripts/destruir-tudo.sh` remove o Kubernetes antes do
      `terraform destroy` (a ordem que evita o `DependencyViolation` das ENIs do balanceador) e
      trata o ECR em etapa própria, com `--manter-ecr` disponível. Não executável: não há conta
      com recursos para esvaziar. Sobrepõe-se à 1.16.
- [x] 6.15 Encerrar o ambiente local: parar o `minikube tunnel` e `minikube delete`

## 7. Fechamento

- [x] 7.1 Registrar no runbook qualquer divergência encontrada entre a spec e o comportamento real
- [x] 7.2 Atualizar o status dos três PRDs em `docs/prds/` de `rascunho` para o estado que refletir
      a verificação concluída
