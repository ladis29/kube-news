# Runbook — Deploy do kube-news no EKS

Este documento tem dois papéis. É o **procedimento** de deploy, para ser seguido comando a
comando, e é o **registro dos erros** cometidos no primeiro deploy real, com o sintoma que
cada um produz e a correção. A segunda parte existe porque quase todos esses erros são
silenciosos: o `kubectl` responde com sucesso e o problema só aparece minutos ou dias depois.

Tudo aqui foi executado de verdade no cluster `kube-news-dev` (conta `992382606185`,
`us-east-1`), não é procedimento teórico.

---

## 1. Ambiente

| Item | Valor |
|---|---|
| Cluster EKS | `kube-news-dev`, Kubernetes 1.36, provisionado por `terraform/environments/dev/` |
| Região | `us-east-1` |
| Nodes | 2× `t3.medium` (nodegroup `kube-news-dev-default`) |
| Registry | `992382606185.dkr.ecr.us-east-1.amazonaws.com/kube-news` |
| Namespace | `kube-news` |
| Manifesto | `k8s/kube-news.yaml` |
| Secret | `k8s/secret.example.yaml` (modelo — **não** é aplicado) |
| Scripts | `scripts/registrar-hosts.sh`, `scripts/destruir-tudo.sh` |
| Exposição | Service `LoadBalancer` → NLB internet-facing |

**Pré-requisitos:** `aws` CLI autenticado, `docker` rodando, `kubectl`, e o endereço IP público
da sua máquina dentro de `public_access_cidrs` do cluster.

---

## 2. Passo a passo

### 2.0 Provisionar a infraestrutura (uma vez por ambiente)

O state fica em S3 com lock nativo (`use_lockfile`, sem tabela DynamoDB). O bucket precisa
existir **antes** do primeiro `init` — é o ovo e a galinha do backend remoto, e por isso ele é
criado por CLI, fora do Terraform. Os comandos estão no cabeçalho de
`terraform/environments/dev/backend.tf`.

```bash
./scripts/verificar-convencoes-tf.sh   # somente leitura: módulos locais, sem workspaces

cd terraform/environments/dev
cp local.auto.tfvars.example local.auto.tfvars   # e ajuste com o seu IP público
terraform init
terraform plan       # 22 recursos: VPC, subnets, NAT, IGW, cluster, nodegroup, IAM
terraform apply
```

`public_access_cidrs` não tem default e recusa `0.0.0.0/0` — esquecer falha o plan em vez de
abrir a API do cluster para a internet (Problemas 1 e 12).

O **ECR não é gerenciado pelo Terraform** de propósito: ele guarda as imagens e precisa
sobreviver a um `destroy` do cluster. Criação no passo 2.3, remoção na etapa 4 do
`scripts/destruir-tudo.sh`.

`scripts/verificar-convencoes-tf.sh` confere duas convenções que quebram caro e em silêncio:
todo módulo vem de `../../modules/` (nada de registry ou Git) e nenhum ambiente é selecionado
por `terraform workspace` — ambiente aqui é pasta. Ele não roda `terraform` nem toca no state,
então pode rodar a qualquer momento.

### 2.1 Registrar o cluster no kubeconfig

```bash
aws eks update-kubeconfig --name kube-news-dev --region us-east-1 --alias kube-news-dev
kubectl get nodes
```

Os nodes precisam aparecer `Ready`. Se o comando travar até timeout, veja o **Problema 1**.

### 2.2 Buildar a imagem

```bash
docker buildx build --platform linux/amd64 -t kube-news:v01 -f src/Dockerfile src/ --load
```

`--platform linux/amd64` porque os nodes são `t3.medium`, ou seja, amd64: sem fixar a
arquitetura, um build em Apple Silicon gera imagem arm64 que sobe local e falha no cluster
(**Problema 9**).

O contexto de build é `src/`, não a raiz — é lá que estão `package.json` e o `Dockerfile`.

A tag segue o padrão `vNN` (`v01`, `v02`, …). **Nunca `latest`:** com tag móvel, duas réplicas
do mesmo Deployment podem rodar builds diferentes e `kubectl rollout undo` volta para a mesma
tag, ou seja, não volta nada.

### 2.3 Criar o repositório no ECR (uma vez por projeto)

```bash
aws ecr create-repository \
  --repository-name kube-news \
  --region us-east-1 \
  --image-tag-mutability IMMUTABLE \
  --image-scanning-configuration scanOnPush=true
```

`IMMUTABLE` impede sobrescrever uma tag já publicada. É o que torna o rollback confiável — e
significa que toda mudança de código exige tag nova (veja o **Problema 8**).

### 2.4 Login, tag e push

```bash
REG=992382606185.dkr.ecr.us-east-1.amazonaws.com

aws ecr get-login-password --region us-east-1 \
  | docker login --username AWS --password-stdin $REG

docker tag kube-news:v01 $REG/kube-news:v01
docker push $REG/kube-news:v01
```

Confirme que a imagem tem a arquitetura dos nodes (`amd64` neste cluster):

```bash
docker manifest inspect $REG/kube-news:v01 | grep -A3 '"platform"' | grep architecture
```

Um `"architecture": "unknown"` no meio é normal — é o manifesto de atestação do buildx. O que
importa é existir `amd64`. Se só houver `arm64`, veja o **Problema 9**.

### 2.5 Criar namespace e Secret — antes do manifesto

```bash
kubectl create namespace kube-news

kubectl -n kube-news create secret generic kube-news-db \
  --from-literal=username=kubedevnews \
  --from-literal=password="$(openssl rand -base64 24 | tr -d '/+=' | head -c 24)" \
  --dry-run=client -o yaml | kubectl apply -f -
```

**A ordem importa.** O Secret precisa existir antes dos Deployments, senão os pods ficam em
`CreateContainerConfigError`. E ele é criado por comando, não por `apply` do manifesto — a
razão está no **Problema 4**, que é o erro mais caro desta lista.

Em ambiente que não seja lab, a senha vem do gerenciador de secrets, não do `openssl`.

### 2.6 Aplicar o manifesto

```bash
kubectl apply -f k8s/kube-news.yaml

kubectl -n kube-news rollout status deployment/postgres  --timeout=180s
kubectl -n kube-news rollout status deployment/kube-news --timeout=240s
```

Sobem 6 objetos: Namespace, ConfigMap, Deployment + Service do Postgres, Deployment + Service
da aplicação.

### 2.7 Validar — aplicar não é a mesma coisa que funcionar

Esta etapa não é opcional. `rollout status` dizendo "successfully rolled out" só prova que os
pods ficaram `Ready`, não que a aplicação faz o que deveria.

```bash
# 1. Pods de pé, sem restarts
kubectl -n kube-news get pods -o wide

# 2. Readiness colocou os pods no Service (lista vazia = problema, veja Problema 7)
kubectl -n kube-news get endpoints
# No Kubernetes 1.33+ esse comando avisa que v1 Endpoints está depreciado. O aviso é
# inofensivo; o equivalente moderno é:
#   kubectl -n kube-news get endpointslices

# 3. Endereço público
LB=$(kubectl -n kube-news get svc kube-news -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')

# 4. Probes respondendo
curl -s -w " [%{http_code}]\n" http://$LB/health   # {"state":"up","machine":"<pod>"}
curl -s -w " [%{http_code}]\n" http://$LB/ready    # Ok

# 5. Fluxo real: grava no banco e lê de volta
curl -s -o /dev/null -w "POST -> %{http_code}\n" -X POST http://$LB/api/post \
  -H 'Content-Type: application/json' \
  -d '{"artigos":[{"title":"Teste de deploy","resumo":"validacao","description":"conteudo"}]}'
curl -s http://$LB/ | grep -c "Teste de deploy"    # precisa retornar 1

# 6. Tráfego alternando entre as réplicas
for i in $(seq 1 8); do curl -s http://$LB/health | grep -o 'kube-news-[a-z0-9-]*'; done | sort | uniq -c
```

Critérios de sucesso: pods `1/1` com `RESTARTS 0`, endpoints com um IP por pod pronto, os dois
`curl` de saúde em 200, o post gravado aparecendo na home, e mais de um hostname na última
checagem.

O NLB leva de 1 a 3 minutos para aceitar tráfego depois de criado. Antes disso o `curl` falha
com timeout — espere e repita antes de investigar.

### 2.8 Acessar por um nome amigável, sem domínio registrado

O hostname que a AWS dá ao balanceador é público e resolve de qualquer lugar — para testar,
basta abri-lo no navegador com `http://` explícito (o Service só expõe a porta 80; sem o
prefixo, o navegador tenta HTTPS e falha).

Para usar um nome próprio sem registrar domínio, o script mapeia os IPs do balanceador no
`/etc/hosts`:

```bash
./scripts/registrar-hosts.sh                    # kubenews-ladis.com
./scripts/registrar-hosts.sh app.exemplo.local  # outro nome
./scripts/registrar-hosts.sh --dry-run          # mostra o bloco sem gravar
./scripts/registrar-hosts.sh --remove           # desfaz
```

Ele lê o endereço atual do Service, resolve **todos** os IPs (um por AZ, preservando o
failover) e reescreve o bloco inteiro entre marcadores — rodar de novo atualiza em vez de
acumular. Ao final valida com `curl`, não com `ping`: balanceador da AWS não responde a ICMP,
e o `100% packet loss` faria parecer erro quando está tudo certo.

Vale saber que o mapeamento fixa IPs. Quando o Service for recriado, eles mudam e o nome passa
a apontar para o vazio — o sintoma é o navegador dando timeout enquanto o nome ainda resolve.
A correção é rodar o script de novo.

Sem domínio e sem `/etc/hosts`, o túnel local resolve:

```bash
kubectl -n kube-news port-forward svc/kube-news 8080:80   # http://localhost:8080
```

---

## 3. Problemas conhecidos e correções

Cada item traz o sintoma real, a causa e o que fazer. Os problemas 2, 3 e 4 **aconteceram** no
primeiro deploy deste projeto.

### Problema 1 — `kubectl` trava até timeout, sem mensagem útil

**Sintoma:** qualquer `kubectl` fica pendurado e falha com timeout de conexão. O cluster está
`ACTIVE` no console.

**Causa:** o endpoint público do EKS só aceita os CIDRs de `public_access_cidrs`. Hoje é
`168.194.38.89/32` — um único IP. Quando seu IP público muda (troca de rede, reconexão do
provedor), o acesso morre sem aviso.

**Correção:**

```bash
curl -s https://checkip.amazonaws.com     # seu IP agora
aws eks describe-cluster --name kube-news-dev --region us-east-1 \
  --query "cluster.resourcesVpcConfig.publicAccessCidrs"
```

Se divergirem, atualize `public_access_cidrs` (em `local.auto.tfvars` ou
`TF_VAR_public_access_cidrs`) e rode `terraform apply`.

**Como evitar:** confira o IP antes de culpar o cluster. É o primeiro teste, não o último.

---

### Problema 2 — `--dry-run=server` falha com `namespaces "kube-news" not found`

**Sintoma:**

```
namespace/kube-news created (server dry run)
Error from server (NotFound): namespaces "kube-news" not found
```

repetido para cada objeto do arquivo.

**Causa:** não é defeito do manifesto. No dry-run o namespace não é criado de verdade, e o
servidor não tem onde validar os objetos que vivem dentro dele.

**Correção:** crie o namespace primeiro, depois valide o resto.

```bash
kubectl create namespace kube-news --dry-run=client -o yaml | kubectl apply -f -
kubectl apply --dry-run=server -f k8s/kube-news.yaml
```

**Cuidado ao construir esse comando** — foi aqui que um pipe mal montado
(`kubectl apply --dry-run=client -o yaml | kubectl apply -f -`) aplicou o manifesto **de
verdade** quando a intenção era só validar. `--dry-run` no primeiro comando não protege nada
se o segundo comando do pipe for um `apply` real. Leia o comando inteiro antes de rodar.

---

### Problema 3 — a AWS criou um Classic Load Balancer em vez de NLB

**Sintoma:** o Service ganha um DNS e responde normalmente, então parece certo. O DNS tem o
formato `<hash>-<numero>.us-east-1.elb.amazonaws.com` e:

```bash
aws elbv2 describe-load-balancers --region us-east-1   # vazio
aws elb   describe-load-balancers --region us-east-1   # o LB aparece aqui
```

`elb` (v1) é Classic; `elbv2` é NLB/ALB.

**Causa:** sem o AWS Load Balancer Controller instalado, quem provisiona é o cloud provider
nativo do EKS — e o default dele é Classic LB, tecnologia legada. Só a annotation muda isso:

```yaml
metadata:
  annotations:
    service.beta.kubernetes.io/aws-load-balancer-type: "nlb"
    service.beta.kubernetes.io/aws-load-balancer-scheme: "internet-facing"
```

**Correção — e o detalhe que custa caro:** o tipo do LB é lido **apenas na criação** do
Service. Adicionar a annotation num Service que já existe não converte nada. É preciso deletar
e recriar, **o que troca o DNS público**:

```bash
kubectl -n kube-news delete svc kube-news
kubectl apply -f k8s/kube-news.yaml
kubectl -n kube-news get svc kube-news -o jsonpath='{.metadata.annotations}'
```

Se houver DNS apontando para o endereço antigo, atualize — o nome anterior deixa de existir.

**Como evitar:** confira a annotation **antes** do primeiro apply, e confirme o tipo do LB pela
AWS depois. `kubectl get svc` mostrando um EXTERNAL-IP não diz qual tecnologia de balanceador
está por trás.

---

### Problema 4 — `kubectl apply` sobrescreve a senha do banco

**O erro mais perigoso da lista, porque a quebra é adiada.**

**Sintoma:** o deploy funciona. Dias depois, um restart qualquer de pod (rollout, reagendamento,
liveness) faz a aplicação começar a falhar com erro de autenticação no Postgres. Nada mudou no
código, e o último `apply` foi "sem alterações".

**Causa:** o Secret estava dentro de `k8s/kube-news.yaml` com um placeholder
(`password: "<DB_PASSWORD>"`). Todo `kubectl apply -f k8s/kube-news.yaml` reescreve o objeto no
cluster e devolve o placeholder. Os pods que já estão rodando **não** percebem — variável de
ambiente é injetada na criação do pod. O estrago só aparece no próximo restart, longe da causa.

**Correção estrutural (já aplicada neste repositório):** o Secret saiu do manifesto principal e
virou `k8s/secret.example.yaml`, que é modelo e não é aplicado. O Secret real é criado por
comando (passo 2.5). Assim o `apply` do dia a dia nunca toca na credencial.

**Se já aconteceu:**

```bash
# 1. Recrie o Secret com a senha correta
kubectl -n kube-news create secret generic kube-news-db \
  --from-literal=username=kubedevnews --from-literal=password="$NOVA_SENHA" \
  --dry-run=client -o yaml | kubectl apply -f -

# 2. Postgres primeiro — sem volume, o initdb refaz o usuário com a nova senha
kubectl -n kube-news rollout restart deployment/postgres
kubectl -n kube-news rollout status  deployment/postgres

# 3. Depois a aplicação
kubectl -n kube-news rollout restart deployment/kube-news
```

**A ordem não é detalhe.** O Postgres grava a senha no `initdb`, na primeira subida. Mudar a
variável de ambiente **não** altera um usuário que já existe. Reiniciar a aplicação antes do
banco só troca um lado da credencial e mantém a falha.

**Verificação de que a correção pegou:**

```bash
kubectl apply -f k8s/kube-news.yaml
kubectl -n kube-news get secret kube-news-db -o jsonpath='{.data.password}' | base64 -d | wc -c
```

O tamanho precisa continuar sendo o da senha real depois do `apply`.

---

### Problema 5 — pods em `CrashLoopBackOff` na primeira subida

**Sintoma:** os pods da aplicação reiniciam em ciclo. Nos logs, `ECONNREFUSED` para a porta
5432 e um stack trace fatal do Node.

**Causa:** `initDatabase()` chama `seque.sync({alter: true})` sem `.catch()`
(`src/models/post.js`). No Node 20, promise rejeitada sem tratamento **derruba o processo**. Se
o banco ainda não aceita conexão, a aplicação não fica lenta: ela morre.

**Por que probe não resolve:** `startupProbe` cobre boot **lento**. Aqui o container já
terminou antes da primeira sondagem — não há processo para sondar. O que cobre dependência que
precisa existir *antes* do processo iniciar é um `initContainer`, e o manifesto já tem um
(`wait-postgres`), que segura o pod até o `pg_isready` passar.

**Regra para lembrar:** boot lento é `startupProbe`; boot que morre é `initContainer`.

> **Mudou (2026-08-13).** `initDatabase()` passou a tratar a rejeição e tentar reconectar com
> backoff exponencial (teto de 30s, tentativas infinitas). O boot deixou de morrer: sem banco, a
> aplicação **espera**. Duas consequências:
>
> - Este sintoma não aparece mais no caminho normal. Para reproduzi-lo em aula, suba com
>   `DB_BOOT_RETRY=false` — a rejeição volta a ser não tratada e o processo morre como antes.
> - O `initContainer` `wait-postgres` continua justificado, mas agora por outro motivo: sem ele o
>   pod fica `Running` e não `Ready` durante a espera, poluindo o rollout. A regra acima segue
>   válida como conceito — o que mudou foi qual dos dois casos esta aplicação é.
>
> Em compensação, `/ready` passou a refletir o banco (`src/system-life.js`): com o Postgres fora,
> a aplicação responde `/health` com 200 (o processo está vivo) e `/ready` com 500 (não deve
> receber tráfego). É a distinção liveness × readiness que o manifesto pressupõe.

**Se aparecer mesmo com o init:** o banco não está subindo. Investigue o Postgres primeiro.

```bash
kubectl -n kube-news logs deployment/kube-news -c wait-postgres
kubectl -n kube-news logs deployment/postgres
```

---

### Problema 6 — pods em `ErrImagePull` / `ImagePullBackOff`

**Sintoma:** `Failed to pull image ... not found` ou erro de autorização.

**Causas possíveis, em ordem de frequência:**

1. **Imagem local, não publicada.** `image: kube-news:v01` sem registry não existe para o EKS.
   O nó tenta buscar no Docker Hub e não acha. A imagem precisa do endereço completo do ECR.
2. **Tag que não existe no repositório.** Confira:
   ```bash
   aws ecr describe-images --repository-name kube-news --region us-east-1 \
     --query "imageDetails[].imageTags"
   ```
3. **Nó sem permissão de pull.** A role do nodegroup precisa de
   `AmazonEC2ContainerRegistryReadOnly` (o Terraform já anexa).

**Correção:** publique a imagem (passo 2.4) e use a URI completa na linha `image:`.

---

### Problema 7 — o Service não responde, `endpoints` vazio

**Sintoma:** `curl` no LB dá timeout ou 502, e:

```bash
kubectl -n kube-news get endpoints kube-news   # ENDPOINTS: <none>
```

**Causa:** endpoint vazio significa exatamente uma de duas coisas.

1. **O selector não casa com nenhum pod.** Confira que o selector do Service usa só o par
   imutável (`app.kubernetes.io/name` + `app.kubernetes.io/instance`). Selector que inclui
   `version` para de casar no release seguinte.
2. **Nenhum pod está `Ready`.** Só pod pronto entra nos endpoints — é a readiness que controla
   isso. Investigue a probe:
   ```bash
   kubectl -n kube-news describe pod <pod> | grep -A5 Readiness
   kubectl -n kube-news logs <pod>
   ```

---

### Problema 8 — `docker push` recusado: tag imutável

**Sintoma:** `tag invalid: The image tag 'v01' already exists ... and cannot be overwritten`.

**Causa:** o repositório é `IMMUTABLE`, de propósito. Não é bug.

**Correção:** publique com tag nova e atualize o manifesto.

```bash
docker buildx build --platform linux/amd64 -t kube-news:v02 -f src/Dockerfile src/ --load
docker tag kube-news:v02 $REG/kube-news:v02
docker push $REG/kube-news:v02
```

No `k8s/kube-news.yaml`, atualize **dois** lugares: a linha `image:` e a label
`app.kubernetes.io/version` (no metadata do Deployment e no pod template). Depois:

```bash
kubectl apply -f k8s/kube-news.yaml
kubectl -n kube-news rollout status deployment/kube-news
```

---

### Problema 9 — `exec format error` no container

**Sintoma:** o pod entra em `CrashLoopBackOff` e o log traz só `exec format error`.

**Causa:** a imagem foi buildada para uma arquitetura diferente da dos nodes — típico de build
em Mac Apple Silicon (`arm64`) indo para nodes `t3.medium` (`amd64`). Sem `--platform`, o
`docker build` assume a arquitetura da máquina de quem builda, e o erro só aparece no cluster.

**Correção:** o comando de build do passo 2.2 já fixa `--platform linux/amd64` — este problema
só alcança quem publicou com um comando antigo, sem a flag. Rebuilde e republique com tag nova
(a tag anterior é `IMMUTABLE`, veja o **Problema 8**):

```bash
docker buildx build --platform linux/amd64 -t kube-news:v02 -f src/Dockerfile src/ --load
```

---

### Problema 10 — os posts somem sozinhos

**Sintoma:** os artigos criados desaparecem depois de um tempo ou de um deploy.

**Causa:** **não é bug — é o desenho atual.** O Postgres roda sem volume, por decisão
explícita. Os dados vivem na camada gravável do container e são perdidos a cada restart,
rollout ou reagendamento do pod, inclusive quando a liveness reinicia o container. O
`sync({alter: true})` recria o schema vazio na subida, então a aplicação volta funcionando e
sem dados — o que faz o sintoma parecer intermitente.

**Se precisar persistir:** o caminho é `StatefulSet` com `volumeClaimTemplates`, não acrescentar
um PVC ao Deployment. Note que o `docker-compose.yml` **tem** volume (`db-data`): local o dado
persiste, no cluster não. É uma divergência conhecida entre os dois ambientes.

---

### Problema 11 — `terraform destroy` falha com `DependencyViolation`

**Sintoma:** o destroy roda por vários minutos, apaga cluster e nodegroup, e então falha ao
deletar subnet ou VPC:

```
Error: deleting EC2 Subnet (subnet-0b34...): DependencyViolation:
The subnet has dependencies and cannot be deleted.
```

Sobra um ambiente pela metade: cluster fora, rede presa — e o balanceador **continua sendo
cobrado**.

**Causa:** o load balancer não é do Terraform. Foi o Kubernetes que o criou, quando o Service
`type: LoadBalancer` subiu, e ele mantém uma ENI em cada subnet gerenciada pelo Terraform.
Enquanto essas interfaces existirem, a subnet não pode ser deletada.

**Correção:** remova os objetos do Kubernetes **antes**, e só siga quando o balanceador tiver
sumido de verdade.

```bash
kubectl delete -f k8s/kube-news.yaml
# esperar sumir (leva 1-2 min)
aws elbv2 describe-load-balancers --region us-east-1 --query "LoadBalancers[].LoadBalancerName"
aws ec2 describe-network-interfaces --region us-east-1 \
  --filters Name=description,Values="ELB net/*" --query "NetworkInterfaces[].NetworkInterfaceId"
# só então
terraform destroy
```

**Se já falhou:** apague o balanceador na mão (ou reaplique o Service e delete pelo `kubectl`),
espere as ENIs sumirem e rode `terraform destroy` de novo — ele é idempotente e continua de
onde parou.

**Como evitar:** use `./scripts/destruir-tudo.sh`, que faz exatamente essa sequência e espera a
liberação antes de chamar o Terraform.

---

### Problema 12 — `terraform destroy` para num prompt pedindo `var.public_access_cidrs`

**Sintoma:** o comando trava esperando entrada:

```
var.public_access_cidrs
  CIDRs autorizados no endpoint público.
  Enter a value:
```

**Causa:** a variável não tem default **de propósito** — esquecer de defini-la deve falhar o
plan, em vez de abrir o endpoint da API para `0.0.0.0/0` silenciosamente. O `local.auto.tfvars`
não é versionado, então numa máquina nova ele não existe.

**Correção:** no destroy o valor é irrelevante (tudo será apagado), mas precisa existir e ser
uma lista HCL válida. No prompt, digite:

```
["168.194.38.89/32"]
```

Ou, melhor, defina antes e nunca mais responda prompt:

```bash
export TF_VAR_public_access_cidrs="[\"$(curl -s https://checkip.amazonaws.com)/32\"]"
# ou, permanente para este ambiente:
cp local.auto.tfvars.example local.auto.tfvars   # e ajuste o CIDR
```

Em pipeline, um prompt interativo trava o job até o timeout. `scripts/destruir-tudo.sh` define
a variável a partir do IP público atual justamente para não depender disso.

---

### Problema 13 — o container demora 10s (ou 30s) para parar e morre com exit 137

**Sintoma:** `docker compose stop app` consome os 10s inteiros de timeout e o container sai com
`exit code 137` (SIGKILL). No cluster, o mesmo efeito custa os 30s do `terminationGracePeriod`
em todo rollout, e o pod aparece em `Terminating` por meia dúzia de ciclos de probe.

**Causa:** o processo é **PID 1** dentro do container, e o kernel não aplica disposição padrão
de sinal ao PID 1 — um sinal sem handler explícito é simplesmente ignorado. `app.listen(8080)`
sozinho não instala nada, então o SIGTERM não tem efeito e o orquestrador acaba recorrendo ao
SIGKILL. O `CMD` em exec form chamando `node` direto (em vez de `npm start`) resolve o
**repasse** do sinal; o **tratamento** é outra coisa e mora na aplicação.

**Correção:** já aplicada em `src/server.js` — o retorno de `app.listen` é guardado e
`SIGTERM`/`SIGINT` fecham o servidor:

```js
const servidor = app.listen(8080);
['SIGTERM', 'SIGINT'].forEach((sinal) => {
    process.on(sinal, () => servidor.close(() => process.exit(0)));
});
```

Confira com `time docker compose stop app`: a parada passa a ser de frações de segundo, com
exit code 0. Esta foi a única divergência entre a spec e o comportamento real encontrada na
verificação local da change `plataforma-kube-news`.

---

## 4. Operações do dia a dia

```bash
# Logs
kubectl -n kube-news logs -f deployment/kube-news
kubectl -n kube-news logs deployment/kube-news --previous     # do container que morreu

# Estado geral
kubectl -n kube-news get all
kubectl -n kube-news describe pod <pod>
kubectl -n kube-news get events --sort-by=.lastTimestamp | tail -20

# Consumo real — para calibrar requests/limits
kubectl -n kube-news top pod --containers

# Rollback para o release anterior
kubectl -n kube-news rollout undo deployment/kube-news
kubectl -n kube-news rollout history deployment/kube-news

# Escalar
kubectl -n kube-news scale deployment/kube-news --replicas=3

# Abrir o banco (sem expor o Service)
kubectl -n kube-news exec -it deployment/postgres -- psql -U kubedevnews -d kubedevnews

# Acessar a app sem passar pelo LB
kubectl -n kube-news port-forward svc/kube-news 8080:80
```

---

## 5. Custos e teardown

Rodando neste ambiente:

| Recurso | Ordem de custo |
|---|---|
| NLB (Service `LoadBalancer`) | ~US$16–20/mês + tráfego |
| NAT Gateway (Terraform, `single_nat_gateway`) | ~US$32/mês |
| 2× `t3.medium` | conforme uso |
| ECR | centavos (imagem de 238MB) |

### Destruir com o script (recomendado)

```bash
./scripts/destruir-tudo.sh --dry-run   # mostra o plano, não executa nada
./scripts/destruir-tudo.sh             # pede confirmação ("destruir")
./scripts/destruir-tudo.sh --so-app    # só o Kubernetes: mata o NLB, mantém o cluster
./scripts/destruir-tudo.sh --verificar # read-only: sobrou algo cobrando?
```

O script existe por causa da **ordem**, que é onde o dinheiro vaza. Ele executa:

1. remove os objetos do Kubernetes (o Service some e a AWS destrói o balanceador);
2. **espera** o balanceador e as ENIs sumirem de fato, com timeout de ~10 min;
3. `terraform destroy` (define `TF_VAR_public_access_cidrs` a partir do seu IP, senão o
   comando trava num prompt interativo);
4. apaga o repositório ECR, que não está no state do Terraform;
5. limpa rastros locais (contexto do kubeconfig, bloco do `/etc/hosts`, login do docker);
6. verifica na conta que não sobrou cluster, VPC, NAT, EIP, EC2, balanceador, EBS nem ECR.

O passo 2 é o que evita o **Problema 11**. Se o balanceador não sumir no prazo, o script
aborta em vez de seguir para o `terraform destroy` e falhar no meio.

Para derrubar só o custo por hora mantendo o cluster para continuar testando, use `--so-app`:
ele para depois do passo 2.

### Destruir na mão

```bash
# 1. Kubernetes primeiro — é isso que remove o NLB e libera as ENIs
kubectl delete -f k8s/kube-news.yaml
kubectl -n kube-news delete secret kube-news-db

# 2. Confirme que sumiu ANTES de seguir (ambas as listas precisam voltar vazias)
aws elbv2 describe-load-balancers --region us-east-1 --query "LoadBalancers[].LoadBalancerName"
aws ec2 describe-network-interfaces --region us-east-1 \
  --filters Name=description,Values="ELB net/*" --query "NetworkInterfaces[].NetworkInterfaceId"

# 3. Infraestrutura
cd terraform/environments/dev
export TF_VAR_public_access_cidrs="[\"$(curl -s https://checkip.amazonaws.com)/32\"]"
terraform init && terraform destroy

# 4. O que o Terraform não conhece
aws ecr delete-repository --repository-name kube-news --region us-east-1 --force
```

**O bucket S3 do state permanece**, de propósito — é onde o state mora, e ele fica fora
desta configuração.

---

## 6. Lições que valem além deste projeto

- **"Aplicou" não é "funciona".** `kubectl apply` e `rollout status` provam entrega de YAML e
  pods prontos. Só exercitar um fluxo real de escrita e leitura prova a aplicação.
- **Os piores erros são os adiados.** Secret sobrescrito (Problema 4) e annotation ausente
  (Problema 3) não geram erro nenhum no momento do apply. Todo passo que "funcionou" merece
  uma verificação independente — pela AWS, pelo objeto vivo, pelo comportamento.
- **Leia o comando inteiro antes de rodar**, especialmente com pipe. Um `--dry-run` no começo
  não protege um `apply` no fim.
- **Configuração que o cluster não lê não existe.** O que vale é o objeto vivo
  (`kubectl get -o yaml`), não o que está no arquivo. Foi assim que o Classic LB apareceu.
- **A ordem das operações é parte do procedimento.** Secret antes dos Deployments; banco antes
  da aplicação na troca de senha. Ordem errada produz falhas que parecem outra coisa.
- **Toda decisão do manifesto tem um porquê operacional** — as sete regras estão em
  `.claude/skills/manifestos-k8s/SKILL.md`, com o modo de falha que cada uma previne.
