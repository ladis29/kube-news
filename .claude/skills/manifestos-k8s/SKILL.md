---
name: manifestos-k8s
description: Escreve e revisa manifestos Kubernetes no padrão da operação — recursos sempre declarados, liveness e readiness com propósitos distintos, configuração via ConfigMap/Secret, imagem com tag fixa, Service coerente com a exposição, e labels e namespace no padrão do time. Use ao criar, editar ou revisar qualquer YAML de Deployment, Service, ConfigMap, Secret, Ingress ou namespace, ao publicar uma aplicação em cluster, ao ajustar probes, réplicas ou limites, ou ao pedir revisão de manifesto — mesmo que o pedido não cite "Kubernetes" por nome.
---

# Manifestos Kubernetes

O manifesto é o contrato entre a aplicação e o scheduler. Tudo o que ele não diz, o cluster
decide sozinho — e decide mal: sem `resources` o pod é o primeiro a morrer sob pressão; sem
probe distinta, uma dependência lenta derruba o processo inteiro; sem namespace, o objeto vai
parar onde o `kubectl` estava apontando.

As sete regras abaixo valem para todo YAML deste projeto. Nenhuma é preferência estética —
cada uma descreve um jeito específico de o pod dar errado em produção e funcionar na máquina
de quem escreveu. Entenda o porquê e você saberá aplicá-las nos casos que este documento não
previu.

## 0. Investigue antes de escrever

Nunca escreva YAML sem responder isto **lendo o código**, não supondo:

- **Qual a porta real?** Do arquivo de entrada. Neste projeto: `src/server.js` →
  `app.listen(8080)`, sem env `PORT`. Porta suposta é Service que aponta para o vazio.
- **Existem endpoints de saúde, e são dois?** Procure `/health`, `/ready`, `/healthz`,
  `/livez`. Aqui `src/system-life.js` expõe `/health` e `/ready` com semânticas diferentes —
  é o que torna a regra 2 aplicável sem inventar nada.
- **Quais variáveis de ambiente o código lê, nome a nome?** Aqui `src/models/post.js` lê
  `DB_DATABASE`, `DB_USERNAME`, `DB_PASSWORD`, `DB_HOST`, `DB_PORT`, `DB_SSL_REQUIRE`.
  Nome de env var inventado é falha silenciosa: o pod sobe, usa o default do código e só o
  comportamento errado avisa. Leia também **como** o valor é interpretado — `DB_SSL_REQUIRE`
  é comparado com a string `'true'`, então `"false"` é string, não booleano YAML.
- **A aplicação morre se a dependência não estiver pronta?** Se o processo faz `exit` quando
  o banco não responde no boot, isso é `initContainer`, não probe. **Probe não cobre processo
  que já terminou** — o container morreu antes da primeira sonda, e o pod entra em
  CrashLoopBackOff até a dependência subir.
- **De quais serviços a aplicação depende?** Banco, cache, fila — cada um vira workload e
  Service, e nenhum a mais.
- **Já existem manifestos aqui?** Se existem, o trabalho é **evoluir** o que está lá, não
  impor um padrão novo por cima.

## 1. Recursos sempre declarados

**Nunca um container sem `resources`** — vale para sidecar, initContainer e Job também.

```yaml
resources:
  requests:
    cpu: 100m
    memory: 256Mi
  limits:
    cpu: 500m
    memory: 256Mi   # travada: memória não é compressível
```

- `requests` é o que o scheduler usa para escolher o nó. Sem ele o pod é **BestEffort** e é o
  primeiro despejado quando o nó fica sem memória — inclusive à frente de workloads menos
  importantes que declararam.
- **Memória: `limit == request`.** Memória não é compressível. Estourar não gera lentidão,
  gera OOMKill (exit 137), sem aviso e no meio da requisição. Deixar folga só adia o
  problema para um momento pior, quando o nó já está cheio.
- **CPU: `limit` com folga sobre o `request`.** CPU é compressível — passar do limite gera
  throttling, que atrasa mas não mata. Limit colado no request estrangula justamente o pico
  de boot, que é quando a aplicação mais precisa.
- Os números são **ponto de partida a calibrar com consumo real**, e o manifesto deve dizer
  isso em comentário. Número copiado de outro projeto sem medição é chute com aparência de
  decisão.

Faixas por tipo de workload, QoS e diagnóstico: `references/recursos.md`.

## 2. Liveness e readiness respondem perguntas diferentes

O erro mais comum do ecossistema é apontar as duas para o mesmo endpoint. Aí uma dependência
lenta deixa de ser "sai do balanceador por 10s" e vira "o pod é morto e reiniciado" — e o
reinício não conserta um banco lento, só multiplica o problema.

| Probe | Pergunta | Pode tocar dependência externa? | Postura |
|---|---|---|---|
| `livenessProbe` | O processo travou? | **Nunca** | Tolerante — período longo, `failureThreshold` alto |
| `readinessProbe` | Posso receber tráfego agora? | Sim | Agressiva — período curto, `failureThreshold` baixo |
| `startupProbe` | O boot já terminou? | Depende do boot | Paciente — `failureThreshold` cobrindo o pior boot |

A assimetria tem uma razão só: **matar um pod é caro e demorado; tirá-lo do Service é barato e
reversível na próxima sonda.** Por isso a liveness perdoa e a readiness não.

- **`startupProbe` para boot lento** — é ela que impede a liveness de matar o pod durante a
  inicialização. Enquanto ela não passa, liveness e readiness nem rodam.
- **Boot lento é `startupProbe`; boot que morre é `initContainer`.** Guarde a frase — ela
  resolve a maior parte das dúvidas de "qual probe uso aqui?".
- Neste projeto o par já existe no código: `/health` para liveness (responde só pelo
  processo) e `/ready` para readiness (semântica própria de prontidão). Use cada um no seu
  lugar.
- Se a aplicação **não** tem endpoint de readiness próprio, isso é sinal de que falta código —
  não autorização para reusar o `/health` nos dois.

Receitas por workload, cálculo de janela de boot e anti-padrões: `references/probes.md`.

## 3. Configuração sempre via ConfigMap ou Secret

**Nenhum `value:` literal em `env` para configuração** — nem "só o host", nem "só em dev".
Valor embutido no Deployment significa que mudar configuração exige mudar e revisar o
manifesto da aplicação, e que a mesma informação passa a existir em dois lugares.

- **Não sensível → ConfigMap.** Consuma com `envFrom` quando as chaves já têm o nome exato
  das env vars, ou `configMapKeyRef` chave a chave quando os nomes divergem (o Postgres quer
  `POSTGRES_DB` onde a aplicação quer `DB_DATABASE`).
- **Sensível → Secret com `secretKeyRef`.** **Secret é base64, não criptografia**: qualquer um
  com acesso ao YAML lê o valor. O valor real **não vai versionado** — deixe um placeholder
  (`password: "<DB_PASSWORD>"`) e substitua no apply, a partir do gerenciador de secrets.
  Atenção ao YAML: senha com `#` precisa de aspas, senão o resto vira comentário.
- **Chave usada por dois workloads é declarada uma vez** e referenciada pelos dois. O nome do
  banco vale para a aplicação e para o Postgres — duas cópias divergem em silêncio, e o
  sintoma aparece longe da causa.
- **`checksum/config` nas annotations do pod template.** Mudar um ConfigMap **não** reinicia
  nada: o pod segue rodando com o valor antigo e nada avisa. O hash do bloco de configuração
  dentro do template é o que transforma "mudei a config" em rollout. Inclua no manifesto o
  comando que recalcula:

  ```yaml
  annotations:
    # awk '/^# >>> config-hash-inicio/,/^# <<< config-hash-fim/' k8s/app.yaml | shasum -a 256
    checksum/config: "<sha256>"
  ```

- **Todo valor de ConfigMap é string.** `DB_PORT: "5432"` entre aspas — sem elas o YAML entrega
  um inteiro e o apply falha.

## 4. Imagem sempre com tag fixa

- **Nunca `latest`, nunca tag móvel, nunca sem tag.** Com tag móvel, dois pods do mesmo
  Deployment podem estar rodando builds diferentes, `kubectl rollout undo` volta para a mesma
  tag (ou seja, não volta nada), e ninguém consegue dizer que código está no ar.
- `imagePullPolicy: IfNotPresent` é o par coerente da tag fixa — com tag imutável não há o que
  rebuscar no registry a cada start.
- Quando o requisito é imutabilidade real (produção, compliance), fixe por digest:
  `image: app@sha256:...`. Tag pode ser reescrita no registry; digest não.
- A mesma tag vira `app.kubernetes.io/version` nas labels — e por variar a cada release,
  **fica fora do selector** (regra 6).

## 5. Service coerente com a exposição pretendida

Escolha respondendo **"quem precisa alcançar isto?"**, nunca por hábito:

| Quem consome | Tipo |
|---|---|
| Só pods do cluster (banco, cache, API interna) | `ClusterIP` |
| Tráfego externo, e este é o único serviço de borda | `LoadBalancer` — provisiona LB de verdade, com custo mensal |
| Tráfego externo, vários serviços HTTP | Ingress na frente de `ClusterIP` |
| Sem IP virtual (StatefulSet, descoberta por pod) | Headless (`clusterIP: None`) |
| Lab, acesso por nó específico | `NodePort` — exceção, não default |

- **`targetPort` referencia o nome da porta do container, não o número.** Nome sobrevive à
  mudança de porta no Deployment; número deixa o Service apontando para o nada, sem erro
  nenhum no apply.
- **Selector do Service = o par imutável de labels** (`name` + `instance`), o mesmo do
  Deployment. Selector com `version` para de casar no próximo release.
- Banco de dados é `ClusterIP` por definição. Expor banco em `LoadBalancer` é incidente de
  segurança, não decisão de arquitetura.

Árvore de decisão, headless, anotações de cloud (o EKS provisiona um Classic LB legado se
faltar `service.beta.kubernetes.io/aws-load-balancer-type: nlb`) e quando trocar N
LoadBalancers por um Ingress: `references/exposicao.md`.

## 6. Labels e namespace no padrão do time

Seis labels, em **todo** objeto:

```yaml
labels:
  app.kubernetes.io/name: kube-news         # a aplicação
  app.kubernetes.io/instance: kube-news-dev # esta instalação
  app.kubernetes.io/component: web          # papel: web | database | worker | cache
  app.kubernetes.io/part-of: kube-news      # o sistema maior
  app.kubernetes.io/managed-by: kubectl     # quem gerencia (kubectl | helm | argocd)
  app.kubernetes.io/version: "v1.0.0"       # varia a cada release
```

- **`selector.matchLabels` = só `name` + `instance`.** `selector` é campo **imutável** no
  Deployment: se `version` entrar ali, o próximo release não passa no `kubectl apply` — só
  deletando e recriando o Deployment, com downtime. Por isso o selector carrega apenas o par
  que nunca muda.
- **Labels do pod template = superconjunto do selector**: as seis, incluindo `component` e
  `version`, que é o que permite filtrar por release depois (`kubectl get pods -l
  app.kubernetes.io/version=v1.0.0`).
- **Todo objeto declara `namespace:` explícito**, e o namespace é dedicado por aplicação,
  criado no próprio manifesto. Sem `namespace:`, o objeto vai para o namespace corrente do
  contexto — que raramente é o que você acha que é, e o erro só aparece depois.
- Ausência de `resources` e ausência de `namespace` são o mesmo tipo de bug: funcionam
  perfeitamente na máquina de quem escreveu.

## 7. Valide antes de entregar

Manifesto que nunca passou por dry-run não está pronto.

```bash
kubectl apply --dry-run=server -f <arquivo>
```

O `--dry-run=server` valida contra o schema real do cluster (campos inexistentes, apiVersion
errada, admission webhooks). O `--dry-run=client` não pega quase nada — use só quando não
houver cluster alcançável, e **diga ao usuário que a validação foi parcial**.

Depois, varra o YAML com este checklist. Cada item é uma das regras acima virando busca:

- [ ] Algum container (inclusive init/sidecar) sem `resources`?
- [ ] Algum `value:` literal em `env` que seja configuração?
- [ ] Alguma imagem com `latest`, tag móvel ou sem tag?
- [ ] Liveness e readiness apontando para o mesmo alvo?
- [ ] Liveness tocando em banco ou outra dependência externa?
- [ ] Algum objeto sem `namespace:`?
- [ ] `version` dentro de `selector.matchLabels`?
- [ ] `targetPort` por número em vez de nome?
- [ ] Tipo de Service coerente com quem consome?

Ofereça o `kubectl apply` ao final, mas **nunca aplique sem confirmação explícita do
usuário** — apply em cluster errado é ainda mais rápido de acontecer que de desfazer.

Ao revisar manifesto existente, o resultado é a lista de violações com o porquê de cada uma,
não uma reescrita silenciosa.

## Qual reference ler

Leia **apenas** o que a tarefa pede — é o que mantém o contexto enxuto.

| Situação | Leia |
|---|---|
| Manifesto novo de ponta a ponta, ou ver o padrão inteiro junto | `references/exemplo-completo.md` |
| Definir ou ajustar probes | `references/probes.md` |
| Dimensionar requests/limits, QoS, OOMKill, throttling | `references/recursos.md` |
| Escolher tipo de Service, Ingress, anotações de cloud | `references/exposicao.md` |
