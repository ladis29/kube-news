---
prd_number: "002"
status: em-progresso
priority: alta
created: 2026-08-13
depends_on: []
references:
  - "docs/runbook-deploy.md"
  - ".claude/skills/terraform/SKILL.md"
  - "scripts/destruir-tudo.sh"
---

# PRD 002: Provisionamento do ambiente AWS para o cluster

## 1. Contexto

- **Produto/área**: infraestrutura do material didático kube-news. É a camada que precisa existir antes de qualquer aula de Kubernetes acontecer em nuvem de verdade.
- **Estado atual**: o runbook descreve um deploy em um cluster gerenciado que **foi** provisionado por código, mas esse código não existe mais no repositório. Hoje o ambiente só poderia ser recriado clicando no console, sem registro do que foi feito.
- **Problema**: sem provisionamento por código, o ambiente é irreprodutível e, pior, **irrastreável na hora de destruir**. O custo dessa camada é o maior de todo o material — é aqui que sobra recurso ligado sendo cobrado quando alguém esquece de apagar algo. Além disso, cada tentativa de recriar o ambiente produz um desenho um pouco diferente, e as aulas seguintes deixam de bater com o que a pessoa vê na tela.

> Contexto técnico (recursos, versões de provider, layout de módulos) vive no runbook e nas convenções do time — aqui só o ponteiro.

## 2. Solução Proposta

### Visão de produto

- O ambiente inteiro é criado a partir do código do repositório, com um comando, e o resultado é sempre o mesmo desenho.
- Antes de criar qualquer coisa, é possível **ver exatamente o que será criado** — e essa pré-visualização não custa nada.
- O acesso administrativo ao cluster é restrito a quem está operando, e esquecer de restringir **falha** em vez de abrir para todo mundo.
- Destruir o ambiente é uma operação confiável, com verificação de que não sobrou nada sendo cobrado.

### Decisões de produto

1. **Ambientes são pastas, não modos de um mesmo código.** Cada ambiente tem seu próprio estado e seus próprios valores. Trocar de ambiente exige mudar de diretório — não existe comando esquecível que faça alguém aplicar em produção achando que era desenvolvimento.
2. **A restrição de acesso não tem valor padrão.** Esquecer de definir quem pode acessar a API do cluster deve **interromper** a operação. A alternativa — um padrão permissivo — expõe o cluster silenciosamente.
3. **O registro de imagens fica fora deste provisionamento.** Ele guarda as imagens publicadas e precisa sobreviver à destruição do cluster; é criado e removido por procedimento próprio.
4. **Um único ponto de saída de internet, e não um por zona.** É o maior custo fixo do ambiente. A contrapartida — a queda de uma zona afeta a saída das demais — é aceita neste ambiente e fica registrada como valor configurável, não como constante.
5. **As máquinas do cluster não são alcançáveis diretamente da internet.** Elas saem para a internet, mas não recebem conexão de fora.

### Fora do escopo

- Ambientes de homologação e produção — a estrutura os comporta, mas só o ambiente de desenvolvimento é entregue aqui.
- Banco de dados gerenciado: o banco roda dentro do cluster (ver PRD 003).
- Domínio próprio e certificado — o acesso é pelo endereço público do balanceador. *(premissa — confirme ou corrija)*
- Monitoramento, alarmes e retenção de logs do plano de controle. *(premissa — confirme ou corrija)*
- Escalonamento automático de máquinas. *(premissa — confirme ou corrija)*

## 3. Funcionalidades

### US01: Provisionar o ambiente de desenvolvimento a partir do código

Como pessoa responsável pelo material, quero criar o ambiente inteiro a partir do repositório, para que qualquer pessoa reproduza o mesmo desenho e eu não dependa de lembrar o que cliquei no console.

**Rules:**
- Um mesmo código aplicado duas vezes produz o mesmo ambiente.
- É possível pré-visualizar tudo o que será criado, sem criar nada e sem custo.
- O código é organizado de forma que o ambiente apenas **compõe** peças reutilizáveis, sem descrever recursos diretamente.
- Nenhuma peça de terceiros não auditada é usada na composição.
- Nenhum segredo é versionado no repositório.

**Edge cases:**
- Credencial ausente ou expirada → a operação falha antes de tentar criar qualquer coisa, com erro explícito.
- Aplicação interrompida no meio → reexecutar continua de onde parou, sem duplicar o que já foi criado.
- Estado do ambiente corrompido → é possível voltar à versão anterior do registro de estado.

### US02: Isolar a rede e manter as máquinas fora do alcance direto da internet

Como pessoa responsável pelo material, quero que as máquinas do cluster não sejam alcançáveis de fora, para ensinar o desenho correto em vez de um atalho de laboratório.

**Rules:**
- As máquinas do cluster ficam em rede privada e não recebem conexão iniciada de fora.
- As máquinas conseguem sair para a internet para obter imagens e atualizações.
- O ambiente ocupa no mínimo duas zonas de disponibilidade.
- A rede é preparada para que o balanceador de tráfego externo seja criado automaticamente na parte pública quando o serviço for publicado (ver PRD 003).

**Edge cases:**
- Rede não marcada corretamente para descoberta pelo cluster → o serviço externo fica pendente indefinidamente, **sem mensagem de erro útil**. Precisa estar coberto por critério de aceite.
- Quantidade de zonas menor que o mínimo exigido → a operação falha na validação, antes de criar qualquer recurso.

### US03: Restringir o acesso administrativo ao cluster

Como pessoa operando o ambiente, quero que só o meu endereço acesse a API do cluster, para não deixar o plano de controle exposto na internet.

**Rules:**
- A lista de endereços autorizados é obrigatória e não possui valor padrão.
- Um valor que autorize a internet inteira é recusado.
- A lista varia por máquina e por rede, portanto não é versionada no repositório.
- Existe um modelo versionado indicando como preencher a lista.

**Edge cases:**
- Valor não informado → a operação para e pede o valor, em vez de assumir um padrão permissivo.
- Endereço público de quem opera muda depois de criado o ambiente → todo acesso administrativo passa a expirar por tempo limite, **sem mensagem indicando a causa**. A correção é atualizar a lista e reaplicar.
- Tentativa de autorizar a internet inteira → a operação é recusada na validação.

### US04: Destruir o ambiente sem deixar recurso sendo cobrado

Como pessoa responsável pelo material, quero destruir tudo com confiança, para que uma aula encerrada não continue gerando custo.

**Rules:**
- A destruição segue uma ordem obrigatória: os objetos criados pelo cluster saem antes da infraestrutura que os sustenta.
- Existe um modo de verificação que apenas relata o que ainda está de pé, sem apagar nada.
- Ao final, é possível confirmar que nenhum recurso cobrável permaneceu.
- O registro de imagens é removido em etapa própria, por não pertencer a este provisionamento.

**Edge cases:**
- Balanceador criado pelo cluster ainda existindo quando a infraestrutura é destruída → a destruição falha no meio e deixa o ambiente pela metade, **com o balanceador continuando a ser cobrado**. É o motivo de a ordem ser obrigatória.
- Destruição parada aguardando um valor obrigatório → em execução automatizada isso trava até o tempo limite; o procedimento precisa fornecer o valor previamente.
- Destruição interrompida no meio → reexecutar continua de onde parou.

## 4. Fluxo de Negócio

```
Encerrar o ambiente
   │
   ▼
Existem objetos do cluster publicados?
   ├── sim ──▶ Remover objetos ──▶ Balanceador liberado? ──┬── sim ──▶ segue
   │                                (aguarda, com limite)  └── não ──▶ PARA e alerta
   │                                                                   (destruir agora
   │                                                                    deixaria custo órfão)
   └── não ──▶ segue
                 │
                 ▼
          Destruir infraestrutura ──▶ Remover registro de imagens ──▶ Verificar conta
                                                                          │
                                                          ┌───────────────┴──────────────┐
                                                     sobrou algo?                    nada sobrou
                                                          │                              │
                                                          ▼                              ▼
                                                    Relata o que sobrou              Encerrado
```

## 5. Critérios de Aceite

### 5a. Critérios de aceite da feature

| Critério | Razão de negócio | Como verificar (observável) |
|---|---|---|
| A pré-visualização lista todo o ambiente sem criar nada | É a proteção antes de gastar dinheiro; precisa ser confiável e gratuita | Executar a pré-visualização e conferir a lista de recursos e a ausência de alterações |
| Lista de endereços autorizados vazia interrompe a operação | Um padrão permissivo exporia o plano de controle | Executar sem o valor e conferir a interrupção |
| Valor autorizando a internet inteira é recusado | Mesma razão, para o erro mais provável | Executar com esse valor e conferir a recusa |
| O código não usa peças de terceiros nem alternância de ambiente por comando | Convenção do time; evita aplicar em ambiente errado e código de terceiro com credencial de administrador | Verificação automatizada do repositório |
| Ambiente ocupa ao menos duas zonas | Requisito do serviço gerenciado de cluster | Conferir na pré-visualização |
| O modo de verificação do encerramento não altera nada | Precisa ser seguro de rodar a qualquer momento | Executar o modo de verificação e conferir que é somente leitura |
| Após o encerramento, nenhum recurso cobrável permanece | É o objetivo econômico da feature | Consultar a conta ao final do procedimento |

**Estado da verificação (change `plataforma-kube-news`):** a inspeção estática do código de
infraestrutura passou, e a lacuna de verificação automatizada de convenções foi fechada com
`scripts/verificar-convencoes-tf.sh`. Os critérios que exigem a conta AWS — pré-visualização do
plano, recusa de `0.0.0.0/0`, encerramento sem recurso órfão — continuam pendentes.

### 5b. Métricas de sucesso

| Métrica | Baseline (fonte) | Meta | Prazo | Mín. aceitável | Responsável |
|---|---|---|---|---|---|
| Recursos cobráveis órfãos após encerramento | 1 (balanceador ficou de pé no primeiro encerramento real — Problema 11 do runbook) | 0 | Na entrega | 0 | Operador do ambiente |
| Custo fixo mensal do ambiente ligado | A levantar — o runbook estima ordens de grandeza, sem medição | Conhecido e declarado antes de ligar | Na entrega | Estimativa documentada | Operador do ambiente |

**Nota:** custo aqui é **restrição declarada e informação de decisão**, não estimativa a ser produzida por este PRD. O baseline sai da fatura real após o primeiro ciclo.

## 6. Milestones

### Milestone 1: Provisionar o ambiente de desenvolvimento

**Por que é um marco:** é o que devolve ao material a capacidade de existir em nuvem de verdade. Antes dele, nenhuma aula de cluster pode ser executada; depois dele, o ambiente é reproduzível por qualquer pessoa a partir do repositório.

**Funcionalidades:** US01, US02

**Checklist de aceite:**
- [ ] A pré-visualização lista todo o ambiente sem criar nada
- [ ] O código não usa peças de terceiros nem alternância de ambiente por comando
- [ ] Ambiente ocupa ao menos duas zonas

**Aprovador:** Autor do material

### Milestone 2: Restringir o acesso administrativo

**Por que é um marco:** transforma "lembrar de restringir" em "não conseguir esquecer". É um comportamento de segurança observável, e o material passa a poder ensinar a diferença entre um padrão seguro e um padrão conveniente.

**Funcionalidades:** US03

**Checklist de aceite:**
- [ ] Lista de endereços autorizados vazia interrompe a operação
- [ ] Valor autorizando a internet inteira é recusado

**Aprovador:** Autor do material

### Milestone 3: Encerrar o ambiente com confiança

**Por que é um marco:** é o marco que o usuário mais sente no bolso. Encerrar deixa de ser um ato de fé e passa a ter verificação — inclusive um modo que só relata, sem apagar.

**Funcionalidades:** US04

**Checklist de aceite:**
- [ ] O modo de verificação do encerramento não altera nada
- [ ] Após o encerramento, nenhum recurso cobrável permanece

**Aprovador:** Operador do ambiente

## 7. Riscos e Dependências

| Risco | Impacto | Mitigação | Status |
|---|---|---|---|
| Ambiente ligado e esquecido gera custo contínuo | Alto | Procedimento de encerramento com verificação, e custo declarado antes de ligar | Monitorando |
| Destruição na ordem errada deixa balanceador órfão sendo cobrado | Alto | Ordem obrigatória, com espera e verificação antes de seguir | Mitigado |
| Endereço público de quem opera mudar e o diagnóstico ser confuso | Médio | Documentado como primeiro item a conferir quando o acesso trava | Mitigado |
| Registro de estado do ambiente depender de um recurso criado fora do código | Médio | Procedimento de preparação documentado junto do próprio arquivo de configuração | Mitigado |
| Rede sem as marcações de descoberta faz o serviço externo ficar pendente sem erro | Médio | Coberto por critério de aceite e por marcação explícita na rede | Mitigado |

**Dependências:**

| Dependência | Tipo | Status | Impacto se bloqueado |
|---|---|---|---|
| Conta em nuvem com permissão para criar rede, cluster e máquinas | Externa | Disponível | Bloqueia todos os milestones |
| Recurso de armazenamento do registro de estado criado previamente | Interna | Pendente | Bloqueia o Milestone 1 |

## 8. Referências

- `docs/runbook-deploy.md` — ambiente de referência, procedimento de encerramento e os Problemas 1, 11 e 12, que originaram US03 e US04
- `.claude/skills/terraform/SKILL.md` — convenções do time: peças próprias, ambientes em pastas, sem alternância por comando
- `scripts/destruir-tudo.sh` — implementação da ordem de encerramento descrita na US04

## 9. Registro de Decisões

- **2026-08-13:** A lista de endereços autorizados não terá valor padrão. Motivo: esquecer deve interromper a operação; um padrão permissivo exporia o plano de controle em silêncio.
- **2026-08-13:** Ambientes serão pastas separadas, sem alternância por comando. Motivo: trocar de diretório é explícito; trocar de modo é esquecível e leva a aplicar no ambiente errado.
- **2026-08-13:** O registro de imagens fica fora deste provisionamento. Motivo: precisa sobreviver à destruição do cluster, então tem ciclo de vida próprio.
- **2026-08-13:** Um único ponto de saída de internet, em vez de um por zona. Motivo: é o maior custo fixo do ambiente; a redução de tolerância a falha é aceita neste ambiente e fica configurável.
- **2026-08-13:** `depends_on` vazio. Motivo: a infraestrutura não pressupõe comportamento de nenhuma outra feature — é o PRD 003 que depende desta.
- **2026-08-13:** A escolha do serviço gerenciado de cluster e do desenho de rede são decisões arquiteturais duráveis e **não** estão registradas aqui como decisão de produto. Motivo: pertencem a um ADR; este PRD apenas as referencia.
