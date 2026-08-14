---
prd_number: "003"
status: em-progresso
priority: alta
created: 2026-08-13
depends_on: ["001", "002"]
references:
  - "docs/runbook-deploy.md"
  - ".claude/skills/manifestos-k8s/SKILL.md"
  - "docs/prds/001-containerizacao-do-portal.md"
  - "docs/prds/002-provisionamento-do-ambiente-aws.md"
---

# PRD 003: Deploy do portal no cluster Kubernetes

## 1. Contexto

- **Produto/área**: é a aula-fim do material kube-news. As duas features anteriores existem para viabilizar esta: sem imagem publicada (PRD 001) e sem cluster (PRD 002), não há o que publicar nem onde.
- **Estado atual**: o runbook descreve, passo a passo, um deploy que **já aconteceu** — inclusive os erros cometidos nele. Mas a declaração desse deploy não existe mais no repositório; o procedimento aponta para um arquivo ausente.
- **Problema**: o material perde exatamente a parte que o justifica. Sem a declaração do deploy, quem estuda não tem o que ler nem o que aplicar, e os doze modos de falha registrados no runbook ficam sem o artefato que os produz. Além disso, boa parte desses erros é **silenciosa**: o comando responde com sucesso e a quebra aparece minutos ou dias depois, o que torna a declaração explícita ainda mais valiosa que o procedimento.

> Contexto técnico (recursos, versões, anotações de nuvem) vive no runbook e nas convenções do time — aqui só o ponteiro.

## 2. Solução Proposta

### Visão de produto

- O portal e seu banco são publicados no cluster a partir de uma declaração única, versionada e legível.
- O que o cluster pergunta ao portal — "você travou?" e "posso te mandar tráfego?" — são perguntas **distintas**, com respostas distintas.
- Configuração e credencial vivem fora da declaração do deploy, e a credencial nunca é sobrescrita por uma publicação de rotina.
- O portal fica acessível de fora por um endereço público, com a tecnologia de balanceamento correta desde a criação.
- É possível dizer qual versão está no ar e voltar para a anterior.

### Decisões de produto

1. **A credencial do banco não faz parte da declaração do deploy.** Se fizesse, cada publicação de rotina a sobrescreveria com um valor de exemplo — e a quebra só apareceria no reinício seguinte, longe da causa. Existe um modelo versionado que documenta o formato, e ele **não** é aplicado.
2. **O banco roda dentro do cluster e sem armazenamento persistente.** Perder os dados a cada reinício não é defeito: é o conteúdo da aula sobre estado em containers, e a divergência com o ambiente local (PRD 001) é intencional e documentada.
3. **A tecnologia do balanceador é declarada desde a criação.** Ela é lida apenas quando o serviço é criado; corrigir depois exige recriar o serviço, e isso **troca o endereço público** — quebrando quem já tinha anotado o anterior.
4. **Mudança de configuração precisa provocar nova publicação.** Alterar configuração sem isso deixa o portal rodando com o valor antigo, sem nenhum aviso.
5. **Nenhum componente sem consumo declarado.** Componente sem declaração de consumo é o primeiro a ser sacrificado quando a máquina fica sob pressão, inclusive na frente de coisas menos importantes.

### Fora do escopo

- Escalonamento automático por carga. *(premissa — confirme ou corrija)*
- Domínio próprio e tráfego criptografado — o acesso é pelo endereço público, em texto claro. *(premissa — confirme ou corrija)*
- Banco com armazenamento persistente no cluster — é decisão consciente (ver Decisão 2); mudar isso é outra feature.
- Publicação automatizada a partir do repositório — a publicação é manual, pelo runbook.
- Segunda aplicação exposta e roteamento por caminho — enquanto houver um só serviço de borda, não se justifica.

## 3. Funcionalidades

### US01: Publicar o portal e o banco no cluster

Como pessoa estudando o material, quero publicar o portal inteiro a partir de uma declaração única, para ver a aplicação rodando no cluster e entender cada objeto criado.

**Rules:**
- Uma única declaração cria o espaço isolado, a configuração, o banco e o portal.
- Todo objeto declara explicitamente em qual espaço isolado vive.
- Todo componente declara o consumo que reserva e o teto que não ultrapassa.
- O portal sobe com mais de uma réplica.
- A versão da imagem é fixa; nenhuma referência móvel é aceita.

**Edge cases:**
- Objeto sem espaço isolado declarado → vai parar no espaço em que o comando estava apontado, que raramente é o esperado, e o erro só aparece depois.
- Banco ainda não pronto quando o portal sobe → o portal aguarda antes de iniciar, sem entrar em ciclo de reinício.
- Validação prévia executada antes de o espaço isolado existir → a validação falha para todos os objetos; o espaço precisa ser criado primeiro.
- Imagem indisponível ou versão inexistente no registro → as réplicas não sobem e o erro indica falha ao obter a imagem.

### US02: Distinguir "está vivo" de "pode receber tráfego"

Como pessoa operando o portal, quero que o cluster faça duas perguntas diferentes ao portal, para que uma dependência lenta tire o portal do tráfego em vez de reiniciá-lo.

**Rules:**
- A verificação de "está vivo" **não** consulta o banco nem qualquer dependência externa.
- A verificação de "pode receber tráfego" consulta o banco e é mais rigorosa e mais frequente.
- Existe uma verificação específica para o período de inicialização, que impede o portal de ser reiniciado enquanto ainda está subindo.
- A mesma distinção vale para o banco: "o processo aceita conexão?" é diferente de "dá para executar consulta com o usuário da aplicação?".

**Edge cases:**
- Banco cai com o portal já publicado → as réplicas saem do conjunto que recebe tráfego, mas **não** são reiniciadas; voltam sozinhas quando o banco retorna.
- As duas verificações apontando para o mesmo alvo → uma dependência lenta passa a matar e reiniciar o portal, o que não conserta a dependência e multiplica o problema.
- Inicialização mais demorada que o previsto → o portal é reiniciado no meio da subida e nunca conclui, entrando em ciclo.

### US03: Manter configuração e credencial fora da declaração do deploy

Como pessoa operando o portal, quero que a credencial do banco não seja tocada por uma publicação de rotina, para não descobrir dias depois que a senha foi sobrescrita.

**Rules:**
- Nenhum valor de configuração é escrito diretamente na declaração do portal.
- A credencial é criada por procedimento próprio, antes da primeira publicação.
- Existe um modelo versionado da credencial, documentado como **não aplicável**.
- Um valor usado por dois componentes é declarado uma única vez e referenciado pelos dois.
- Alterar a configuração provoca uma nova publicação das réplicas.

**Edge cases:**
- Credencial ausente no momento da publicação → as réplicas não iniciam, com erro de configuração de container.
- Credencial sobrescrita por uma publicação de rotina → o portal continua funcionando e só falha no próximo reinício, **longe da causa**. É o modo de falha mais caro do material e a razão desta US existir.
- Troca de senha aplicada na ordem errada → o banco mantém a senha antiga (ela é gravada na primeira inicialização) e a falha permanece; o banco precisa ser reiniciado antes do portal.
- Configuração alterada sem nova publicação → as réplicas seguem com o valor antigo e nada avisa.

### US04: Expor o portal na internet com o tipo certo de balanceador

Como pessoa estudando o material, quero acessar o portal por um endereço público, para ver o resultado do deploy fora do cluster.

**Rules:**
- O portal é o único serviço exposto para fora; o banco é alcançável apenas de dentro do cluster.
- A tecnologia do balanceador é declarada explicitamente, desde a criação do serviço.
- O tráfego é distribuído entre as réplicas prontas.
- O endereço público leva alguns minutos para aceitar tráfego depois de criado.

**Edge cases:**
- Tecnologia do balanceador não declarada → é criado um balanceador de tecnologia legada, e **o serviço responde normalmente**, o que faz tudo parecer correto. Só uma verificação explícita revela.
- Tentativa de corrigir a tecnologia em um serviço já existente → não converte nada; é preciso recriar o serviço, e o endereço público muda.
- Banco exposto para fora → é incidente de segurança, não decisão de arquitetura.
- Endereço acessado logo após a criação → falha por tempo limite; a espera é esperada e não indica erro.

### US05: Identificar e reverter a versão publicada

Como pessoa operando o portal, quero saber qual versão está no ar e voltar para a anterior, para que um deploy ruim seja reversível.

**Rules:**
- A versão em execução é identificável a partir dos próprios objetos publicados.
- É possível voltar para a publicação anterior.
- Trocar a versão exige atualizar tanto a referência da imagem quanto a marcação de versão dos objetos.
- A marcação de versão não participa do critério que associa o serviço às réplicas — ela muda a cada entrega, e o critério de associação precisa ser imutável.

**Edge cases:**
- Marcação de versão incluída no critério de associação → a próxima entrega não pode ser aplicada; só recriando o objeto, com indisponibilidade.
- Referência de imagem atualizada e marcação de versão esquecida → o portal roda a versão nova mas se declara como a antiga, e a informação de "o que está no ar" passa a mentir.
- Reversão com referência de imagem móvel → não volta nada, porque a referência aponta para o mesmo lugar.

## 4. Fluxo de Negócio

```
Publicar o portal
   │
   ▼
Espaço isolado e credencial existem?
   ├── não ──▶ Criar espaço ──▶ Criar credencial por procedimento próprio
   │                             (NUNCA pela declaração do deploy)
   └── sim ──▶ segue
                 │
                 ▼
          Aplicar a declaração ──▶ Banco pronto? ──┬── não ──▶ portal aguarda
                                                    └── sim ──▶ portal inicia
                                                                   │
                                                                   ▼
                                                    "pode receber tráfego?"
                                                       ├── sim ──▶ entra no balanceador
                                                       └── não ──▶ fica fora do tráfego
                                                                   (NÃO é reiniciado)
```

## 5. Critérios de Aceite

### 5a. Critérios de aceite da feature

| Critério | Razão de negócio | Como verificar (observável) |
|---|---|---|
| A declaração é validada contra o cluster antes de ser aplicada | Erro de forma detectado depois já criou objeto pela metade | Executar a validação prévia e conferir que todos os objetos passam |
| Todas as réplicas sobem prontas e sem reinícios | É a definição mínima de deploy bem-sucedido | Conferir o estado das réplicas após a publicação |
| Um artigo criado pela API aparece na página inicial | Prova que o portal fala com o banco no cluster | Criar artigo e conferir que é listado |
| Com o banco parado, as réplicas saem do tráfego e **não** são reiniciadas | É a distinção central da US02 | Parar o banco; conferir que as réplicas ficam não-prontas e o contador de reinícios não muda |
| Com o banco de volta, as réplicas voltam a receber tráfego sozinhas | Recuperação manual não escala | Religar o banco e conferir o retorno |
| Réplica nova criada com o banco fora aguarda antes de iniciar | Evita o ciclo de reinício na primeira subida | Remover uma réplica com o banco parado e conferir que ela aguarda |
| Nenhum componente sem consumo declarado | Componente sem declaração é o primeiro a ser sacrificado sob pressão | Inspeção da declaração |
| Nenhum objeto sem espaço isolado declarado | Sem isso o objeto vai para o lugar errado, e o erro aparece depois | Inspeção da declaração |
| A marcação de versão não participa do critério de associação | Se participar, a próxima entrega não pode ser aplicada | Inspeção da declaração |
| Publicar de rotina não altera a credencial do banco | É o modo de falha mais caro do material | Publicar novamente e conferir que a credencial permanece a real |
| O balanceador criado é do tipo declarado | O tipo errado responde normalmente e parece correto | Consultar a nuvem, não apenas o cluster |
| O tráfego alterna entre as réplicas prontas | Sem isso, ter mais de uma réplica não entrega nada | Requisições repetidas pelo endereço público, conferindo réplicas distintas |

**Estado da verificação (change `plataforma-kube-news`):** a inspeção estática de
`k8s/kube-news.yaml` passou por inteiro — namespace, recursos declarados, probes com propósitos
distintos, annotation de NLB, tag fixa, `checksum/config` conferido e ausência de Secret no
manifesto. Os critérios que exigem o cluster de pé — rollout, tipo do balanceador na AWS,
distribuição entre réplicas e preservação do Secret no reapply — continuam pendentes.

### 5b. Métricas de sucesso

| Métrica | Baseline (fonte) | Meta | Prazo | Mín. aceitável | Responsável |
|---|---|---|---|---|---|
| Modos de falha silenciosos reproduzíveis a partir da declaração | 12 documentados no runbook, 0 reproduzíveis (o artefato não existe) | 12 | Na entrega | 10 | Autor do material |
| Publicações que quebram a credencial do banco | 1 em 1 (aconteceu no primeiro deploy real — Problema 4) | 0 | Na entrega | 0 | Operador do ambiente |

## 6. Milestones

### Milestone 1: Colocar o portal no ar no cluster

**Por que é um marco:** é a entrega que o material inteiro persegue — o portal acessível por um endereço público, rodando no cluster, a partir de uma declaração que se pode ler. Anuncia-se como "está no ar".

**Funcionalidades:** US01, US04

**Checklist de aceite:**
- [ ] A declaração é validada contra o cluster antes de ser aplicada
- [ ] Todas as réplicas sobem prontas e sem reinícios
- [ ] Um artigo criado pela API aparece na página inicial
- [ ] Nenhum componente sem consumo declarado
- [ ] Nenhum objeto sem espaço isolado declarado
- [ ] O balanceador criado é do tipo declarado
- [ ] O tráfego alterna entre as réplicas prontas

**Aprovador:** Autor do material

### Milestone 2: Reagir a falha sem reiniciar à toa

**Por que é um marco:** é o comportamento que separa um deploy que "subiu" de um deploy que se sustenta. O usuário passa a ver o portal sair do tráfego e voltar sozinho — que é a lição central sobre verificações de saúde.

**Funcionalidades:** US02

**Checklist de aceite:**
- [ ] Com o banco parado, as réplicas saem do tráfego e não são reiniciadas
- [ ] Com o banco de volta, as réplicas voltam a receber tráfego sozinhas
- [ ] Réplica nova criada com o banco fora aguarda antes de iniciar

**Aprovador:** Autor do material

### Milestone 3: Operar configuração e versão com segurança

**Por que é um marco:** fecha os dois erros mais caros do material — a credencial sobrescrita em silêncio e a versão que não se sabe qual é. Depois deste marco, o dia a dia de operação deixa de ter armadilha adiada.

**Funcionalidades:** US03, US05

**Checklist de aceite:**
- [ ] Publicar de rotina não altera a credencial do banco
- [ ] A marcação de versão não participa do critério de associação

**Aprovador:** Operador do ambiente

## 7. Riscos e Dependências

| Risco | Impacto | Mitigação | Status |
|---|---|---|---|
| Credencial sobrescrita por publicação de rotina, com quebra adiada | Alto | Credencial fora da declaração, criada por procedimento próprio; modelo versionado marcado como não aplicável | Mitigado |
| Balanceador de tecnologia legada criado sem ninguém perceber | Médio | Tecnologia declarada desde a criação e conferida pela nuvem, não pelo cluster | Mitigado |
| Corrigir o balanceador depois troca o endereço público | Médio | Documentado; a conferência acontece antes da primeira publicação | Monitorando |
| Perda de dados a cada reinício do banco confundir quem estuda | Médio | É decisão consciente e vira conteúdo, com a divergência em relação ao ambiente local documentada | Monitorando |
| Consumo declarado ser chute copiado de outro projeto | Médio | Valores declarados como ponto de partida, a calibrar com consumo real medido | Monitorando |
| Serviço externo esquecido antes da destruição da infraestrutura | Alto | Ordem de encerramento definida no PRD 002 | Mitigado |

**Dependências:**

| Dependência | Tipo | Status | Impacto se bloqueado |
|---|---|---|---|
| PRD 001 — imagem publicada e versionada | Interna | Entregue | Bloqueia todos os milestones: não há o que publicar |
| PRD 002 — cluster provisionado e acessível | Interna | Entregue | Bloqueia todos os milestones: não há onde publicar |
| Rede preparada para criação automática do balanceador (PRD 002, US02) | Interna | Entregue | Bloqueia o Milestone 1 |

## 8. Referências

- `docs/runbook-deploy.md` — procedimento de publicação e os doze modos de falha, que originaram a maior parte dos edge cases deste PRD (especialmente Problemas 2, 3, 4, 5, 6, 7 e 10)
- `.claude/skills/manifestos-k8s/SKILL.md` — convenções do time: consumo sempre declarado, verificações com propósitos distintos, versão fixa, espaço isolado explícito
- [PRD 001 — Containerização do portal](001-containerizacao-do-portal.md) — origem da imagem publicada e dos endpoints de saúde que este PRD consome
- [PRD 002 — Provisionamento do ambiente AWS](002-provisionamento-do-ambiente-aws.md) — origem do cluster e da rede onde este deploy acontece

## 9. Registro de Decisões

- **2026-08-13:** A credencial do banco fica fora da declaração do deploy. Motivo: dentro dela, toda publicação de rotina a sobrescreveria e a quebra apareceria no reinício seguinte, longe da causa.
- **2026-08-13:** O banco roda no cluster sem armazenamento persistente. Motivo: a perda de dados é o conteúdo da aula sobre estado em containers; a divergência com o ambiente local é intencional.
- **2026-08-13:** A tecnologia do balanceador é declarada desde a criação. Motivo: é lida apenas na criação, e corrigir depois troca o endereço público.
- **2026-08-13:** A marcação de versão fica fora do critério de associação entre serviço e réplicas. Motivo: o critério é imutável; incluir algo que muda a cada entrega impediria a próxima publicação.
- **2026-08-13:** `depends_on: ["001", "002"]`. Motivo: a publicação pressupõe a imagem versionada (001) e o cluster com a rede preparada (002); ambas são dependências reais e específicas, não apenas temas relacionados.
- **2026-08-13:** Roteamento por caminho para múltiplos serviços ficou fora do escopo. Motivo: existe um único serviço de borda; a alternativa só passa a valer com mais de um.
