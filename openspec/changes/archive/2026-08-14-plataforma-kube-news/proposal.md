## Why

O kube-news existe para ensinar o ciclo de containers e Kubernetes, mas o repositório não guarda
nenhuma especificação do comportamento que esse ciclo precisa ter — os artefatos que o produzem
(`src/Dockerfile`, `docker-compose.yml`, `terraform/`, `k8s/kube-news.yaml`) já foram escritos e
validados, e os PRDs 001, 002 e 003 foram redigidos depois, de forma retroativa. Sem uma spec
versionada, os doze modos de falha registrados em `docs/runbook-deploy.md` não têm contra o que ser
verificados, e a próxima mudança não tem como saber o que pode quebrar.

Esta change captura o baseline entregue como especificação e fecha as duas lacunas encontradas
entre o que os PRDs exigem e o que o repositório de fato faz.

## What Changes

- Passa a existir spec versionada para as três camadas da plataforma: containerização do portal,
  provisionamento do ambiente AWS e deploy no cluster Kubernetes.
- Os critérios de aceite das seções 5a dos PRDs 001, 002 e 003 viram requisitos verificáveis,
  executados contra o que já está no working tree.
- **Lacuna 1 — arquitetura de build não fixada no procedimento padrão.** O PRD 001 (US04) exige que
  a construção fixe a arquitetura de destino, mas `docker build` nos passos 2.2 e de nova versão do
  runbook não passa `--platform`; ele só aparece como remediação do Problema 9, depois de o
  container já ter falhado com `exec format error`. `docker buildx build --platform linux/amd64`
  passa a ser o comando padrão.
- **Lacuna 2 — não existe a verificação automatizada de convenções de Terraform.** O critério de
  aceite do PRD 002 pede "verificação automatizada do repositório" para "não usa peças de terceiros
  nem alternância de ambiente por comando", e nenhum script faz isso hoje. Entra
  `scripts/verificar-convencoes-tf.sh`, somente leitura.

Nenhuma mudança quebra comportamento existente: a spec descreve o que já roda, e as duas correções
são aditivas.

## Capabilities

### New Capabilities

- `containerizacao-do-portal`: subir portal e banco com um comando, imagem de execução enxuta e
  não-root, boot resiliente ao banco indisponível com o modo de falha didático preservado por
  chave de configuração, e publicação de imagem com tag imutável e arquitetura fixada.
- `provisionamento-ambiente-aws`: criar o ambiente inteiro a partir do código, com ambientes em
  pastas e módulos próprios, rede privada para os nós, restrição obrigatória do acesso
  administrativo ao cluster, e encerramento ordenado sem deixar recurso cobrável órfão.
- `deploy-kubernetes`: publicar portal e banco a partir de uma declaração única, com liveness,
  readiness e startup respondendo perguntas distintas, configuração e credencial fora da
  declaração, exposição externa pelo tipo de balanceador correto desde a criação, e versão
  publicada identificável e reversível.

### Modified Capabilities

Nenhuma. `openspec/specs/` está vazio — esta é a primeira população do repositório de specs.

## Impact

- **Specs**: cria `openspec/specs/containerizacao-do-portal/`, `.../provisionamento-ambiente-aws/`
  e `.../deploy-kubernetes/` quando a change for sincronizada.
- **Código e manifestos**: nenhuma alteração de comportamento. `src/`, `k8s/kube-news.yaml`,
  `docker-compose.yml` e `terraform/` são apenas verificados contra a spec.
- **Documentação**: `docs/runbook-deploy.md` muda nos passos de build (§2.2 e procedimento de nova
  versão) para fixar `--platform linux/amd64`.
- **Automação**: novo `scripts/verificar-convencoes-tf.sh`, no estilo somente-leitura de
  `scripts/destruir-tudo.sh --verificar`.
- **Custo**: a verificação de ponta a ponta do deploy exige cluster EKS ligado; as verificações de
  containerização e as de inspeção estática rodam sem custo.

## Fora do escopo

Herdado dos "Fora do escopo" dos três PRDs, e mantido aqui como não-objetivo:

- Ambiente de desenvolvimento com recarga automática de código.
- Migrations de banco — o schema segue recriado a cada subida.
- Pipeline de CI/CD; a publicação continua manual, pelo runbook.
- Autenticação no portal.
- Banco gerenciado (RDS) — o Postgres roda no cluster, sem armazenamento persistente.
- Ambientes de homologação e produção — a estrutura os comporta, só `dev` é entregue.
- Domínio próprio, certificado e tráfego criptografado.
- Monitoramento, alarmes e retenção de logs do plano de controle.
- Escalonamento automático de máquinas e de réplicas.
- Ingress com roteamento por caminho — há um único serviço de borda.
