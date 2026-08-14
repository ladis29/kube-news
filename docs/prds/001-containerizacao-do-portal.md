---
prd_number: "001"
status: em-progresso
priority: alta
created: 2026-08-13
depends_on: []
references:
  - "docs/runbook-deploy.md"
  - ".claude/skills/dockerizar/SKILL.md"
---

# PRD 001: Containerização do portal kube-news

## 1. Contexto

- **Produto/área**: kube-news é um portal de notícias usado como **material didático de containers e Kubernetes**. A aplicação não é o produto: o ciclo de build, deploy e operação é.
- **Estado atual**: a única forma de rodar o portal é `cd src && npm start`, com Node instalado na máquina e um PostgreSQL já de pé e configurado. Não existe imagem publicável.
- **Problema**: quem chega ao material não consegue reproduzir o ambiente. Cada pessoa depende da versão de Node e de Postgres que tem instalada, e as aulas seguintes (Kubernetes, EKS) pressupõem uma imagem que ninguém consegue produzir. O custo não é só de setup: a divergência entre máquinas gera erros que não são da aula.

Um detalhe do estado atual é regra de negócio, não implementação: **hoje o processo morre quando o banco não está disponível no boot**. Esse comportamento é, ao mesmo tempo, uma falha de robustez e um modo de falha didático que o runbook usa como exemplo (Problema 5).

> Contexto técnico (stack, versões, arquitetura) vive no runbook e no TRD — aqui só o ponteiro.

## 2. Solução Proposta

### Visão de produto

- Qualquer pessoa com Docker instalado sobe o portal funcionando com **um comando**, sem instalar Node nem PostgreSQL.
- A **mesma imagem** que roda na máquina de quem estuda é a que vai para o cluster — sem artefato diferente por ambiente.
- A imagem é **publicável e versionada**, de modo que dá para dizer qual código está no ar e voltar para o anterior.
- O portal passa a **esperar** o banco em vez de morrer, sem perder a capacidade de demonstrar o modo de falha antigo sob demanda.

### Decisões de produto

1. **O ambiente local persiste dados; o cluster não.** No compose o banco tem volume; no cluster, não. É divergência consciente: localmente perder o post que se acabou de criar atrapalha o aprendizado, e no cluster a perda **é** a aula (Problema 10 do runbook).
2. **O boot resiliente é o padrão, e o boot frágil é uma opção.** Uma chave de configuração restaura o comportamento antigo, para que o modo de falha continue demonstrável em aula.
3. **Tag imutável, nunca `latest`.** Toda mudança de código exige versão nova. Custa disciplina e é o que torna o rollback uma promessa real.
4. **Sem ambiente de hot reload nesta entrega.** O foco é reprodutibilidade e publicação; recarga automática é conforto de desenvolvimento e abriria um segundo desenho de imagem. *(premissa — confirme ou corrija)*

### Fora do escopo

- Ambiente de desenvolvimento com recarga automática de código (bind mount / watcher).
- Migrations de banco — o schema continua sendo recriado a cada subida.
- Pipeline de CI/CD: a publicação é procedimento manual, seguido pelo runbook.
- Autenticação no portal — não existe hoje e não entra aqui. *(premissa — confirme ou corrija)*

## 3. Funcionalidades

### US01: Subir o ambiente completo com um comando

Como pessoa estudando o material, quero subir o portal e o banco com um único comando, para começar a aula sem gastar tempo instalando dependências.

**Rules:**
- Um comando sobe aplicação e banco de dados juntos, já conectados entre si.
- O portal só começa a receber tráfego depois que o banco aceita conexão — não basta o banco ter "iniciado".
- Os dados criados no ambiente local sobrevivem ao reinício dos containers.
- Nenhum serviço além dos que o portal realmente usa é criado.

**Edge cases:**
- Banco ainda inicializando quando a aplicação sobe → a aplicação aguarda e conecta quando o banco ficar pronto, sem intervenção.
- Porta do portal já ocupada na máquina → o comando falha com erro explícito antes de subir qualquer coisa. *(premissa — confirme ou corrija)*
- Um PostgreSQL já rodando na máquina → não há conflito, porque o banco do ambiente não é publicado na máquina hospedeira.

### US02: Executar o portal a partir de uma imagem enxuta e segura

Como pessoa responsável pelo material, quero que a imagem publicada contenha apenas o necessário para executar, para que ela sirva de bom exemplo e não carregue risco desnecessário.

**Rules:**
- A imagem final não contém ferramentas de build nem dependências de desenvolvimento.
- O processo do portal não roda como administrador dentro do container.
- A imagem declara um mecanismo próprio de verificação de saúde.
- O conteúdo estático (CSS, imagens) e as páginas são servidos corretamente a partir da imagem.

**Edge cases:**
- Diretório de trabalho da imagem configurado errado → o portal responde, mas serve páginas sem CSS nem imagem, **sem nenhum erro registrado**. É falha silenciosa e precisa ser coberta por verificação explícita de aceite.
- Dependências instaladas na máquina hospedeira vazando para a imagem → devem ser ignoradas na construção; caso contrário, a imagem pode conter binários incompatíveis com o sistema-base.
- Encerramento do container → o processo recebe o sinal de término e sai imediatamente, sem esperar tempo limite.

### US03: Sobreviver à indisponibilidade do banco, sem perder o modo de falha didático

Como pessoa estudando o material, quero que o portal espere o banco em vez de morrer, para que uma dependência lenta não vire um ciclo de reinício que eu não sei diagnosticar.

**Rules:**
- Sem banco disponível, o portal permanece de pé e tenta reconectar, com intervalo crescente entre tentativas.
- Enquanto o banco não responde, o portal **não** se declara pronto para receber tráfego.
- A verificação de "processo vivo" e a de "pronto para tráfego" são perguntas distintas e respondidas por endpoints distintos.
- Existe uma chave de configuração que restaura o comportamento antigo (morrer no boot) para uso em aula.

**Edge cases:**
- Banco cai **depois** de o portal já ter subido → o portal continua vivo e deixa de se declarar pronto; volta a se declarar pronto quando o banco retorna.
- Banco nunca sobe → o portal continua tentando indefinidamente; quem decide desistir é quem orquestra, não a aplicação.
- Chave de comportamento antigo ativada e banco fora → o processo termina no boot, como antes.

### US04: Publicar uma versão rastreável da imagem

Como pessoa responsável pelo deploy, quero publicar a imagem com uma versão fixa e não sobrescrevível, para conseguir dizer qual código está no ar e voltar ao anterior quando algo quebrar.

**Rules:**
- Cada publicação usa uma versão nova, no padrão sequencial adotado pelo projeto.
- Uma versão já publicada não pode ser sobrescrita.
- A imagem publicada precisa ser compatível com a arquitetura das máquinas que vão executá-la.
- O registro de imagens sobrevive à destruição do ambiente de execução.

**Edge cases:**
- Tentativa de publicar uma versão que já existe → a publicação é recusada; a correção é publicar uma versão nova, não forçar a sobrescrita.
- Imagem construída em arquitetura diferente da das máquinas de destino → o container falha ao iniciar com erro de formato executável; a construção precisa fixar a arquitetura de destino.

## 4. Fluxo de Negócio

```
Subida do portal
   │
   ▼
Banco responde?
   ├── sim ──▶ Sincroniza schema ──▶ Declara-se PRONTO ──▶ Recebe tráfego
   └── não ──▶ Comportamento resiliente ligado?
                  ├── sim ──▶ Aguarda (intervalo crescente) ──▶ volta a "Banco responde?"
                  │            (processo VIVO, mas NÃO PRONTO)
                  └── não ──▶ Processo termina  (modo de falha didático)
```

## 5. Critérios de Aceite

### 5a. Critérios de aceite da feature

| Critério | Razão de negócio | Como verificar (observável) |
|---|---|---|
| Um comando sobe portal e banco, ambos saudáveis | É a promessa central: reprodutibilidade sem setup manual | Subir o ambiente e conferir que os dois serviços atingem estado saudável |
| Um artigo criado pela API aparece na página inicial | Prova que o portal fala com o banco de verdade, não só que a porta responde | Criar artigo pela API e conferir que ele é listado |
| O conteúdo estático é servido com sucesso | Falha aqui é silenciosa: o portal parece funcionar e entrega página quebrada | Requisitar um arquivo de CSS e uma imagem e conferir sucesso |
| Com o banco parado, o portal continua vivo e deixa de se declarar pronto | É a diferença entre "sai do tráfego" e "é reiniciado à toa" | Parar o banco; conferir que o processo segue e que a prontidão passa a falhar |
| Com o banco de volta, a prontidão retorna sem intervenção | Recuperação manual não escala e não ensina o conceito certo | Religar o banco e conferir a prontidão voltando sozinha |
| Sem banco no boot, o portal aguarda em vez de terminar | Objetivo declarado da US03 | Subir só o portal, conferir que ele espera; subir o banco e ver a conexão se estabelecer |
| Com a chave de comportamento antigo, o processo termina no boot sem banco | O modo de falha precisa continuar demonstrável | Subir com a chave ativa e sem banco; conferir o término do processo |
| Dados criados sobrevivem ao reinício do banco no ambiente local | Perder dado a cada reinício atrapalha o aprendizado | Criar artigo, reiniciar o banco, conferir que o artigo continua listado |
| Uma versão já publicada não pode ser sobrescrita | Sem isso, o rollback não volta nada | Tentar republicar a mesma versão e conferir a recusa |

**Estado da verificação (change `plataforma-kube-news`):** os oito primeiros critérios foram
verificados de ponta a ponta em containers, localmente. O último — recusa de sobrescrever uma versão
já publicada — depende do ECR e continua pendente. A verificação revelou uma divergência, já
corrigida: o processo não tratava SIGTERM (Problema 13 do runbook).

### 5b. Métricas de sucesso

| Métrica | Baseline (fonte) | Meta | Prazo | Mín. aceitável | Responsável |
|---|---|---|---|---|---|
| Passos manuais para ter o portal rodando | 4+ (instalar Node, instalar Postgres, criar banco/usuário, `npm start`) — procedimento atual | 1 comando | Na entrega | 2 comandos | Autor do material |
| Tempo do zero até o portal responder | A levantar — não há medição hoje | < 5 min em máquina com Docker | Na entrega | < 10 min | Autor do material |

**Nota:** o baseline de tempo está "A levantar" porque nunca foi medido; a medição depende de rodar o procedimento antigo em uma máquina limpa.

## 6. Milestones

### Milestone 1: Rodar o portal com um comando

**Por que é um marco:** é a promessa que se anuncia para quem chega ao material — deixa de existir a barreira de instalar Node e PostgreSQL. Sem isso, nenhuma aula seguinte começa.

**Funcionalidades:** US01, US02

**Checklist de aceite:**
- [ ] Um comando sobe portal e banco, ambos saudáveis
- [ ] Um artigo criado pela API aparece na página inicial
- [ ] O conteúdo estático é servido com sucesso
- [ ] Dados criados sobrevivem ao reinício do banco no ambiente local

**Aprovador:** Autor do material

### Milestone 2: Sobreviver ao banco indisponível

**Por que é um marco:** muda o comportamento observável do produto em falha — o portal deixa de reiniciar em ciclo e passa a sair do tráfego enquanto se recupera. É o conceito que a aula de probes vai usar depois.

**Funcionalidades:** US03

**Checklist de aceite:**
- [ ] Com o banco parado, o portal continua vivo e deixa de se declarar pronto
- [ ] Com o banco de volta, a prontidão retorna sem intervenção
- [ ] Sem banco no boot, o portal aguarda em vez de terminar
- [ ] Com a chave de comportamento antigo, o processo termina no boot sem banco

**Aprovador:** Autor do material

### Milestone 3: Publicar versão rastreável

**Por que é um marco:** é o que destrava todo o resto do material — sem imagem publicada não há deploy em cluster. E é o marco que torna "qual código está no ar?" uma pergunta respondível.

**Funcionalidades:** US04

**Checklist de aceite:**
- [ ] Uma versão já publicada não pode ser sobrescrita
- [ ] A imagem publicada é compatível com a arquitetura das máquinas de destino

**Aprovador:** Autor do material

## 7. Riscos e Dependências

| Risco | Impacto | Mitigação | Status |
|---|---|---|---|
| O boot resiliente apaga um modo de falha que o material usa como aula (Problema 5 do runbook) | Médio | Chave de configuração restaura o comportamento antigo; runbook atualizado com a mudança | Mitigado |
| Divergência entre o ambiente local (com persistência) e o cluster (sem) confunde quem estuda | Médio | A divergência é documentada e vira conteúdo — é o Problema 10 do runbook | Monitorando |
| Versão de runtime mais nova quebrar bibliotecas antigas do projeto | Médio | Validar executando o portal no container antes de considerar entregue | Mitigado |
| Disciplina de versão nova a cada mudança ser contornada com sobrescrita | Alto | O registro recusa sobrescrita por configuração, não por convenção | Mitigado |

**Dependências:**

| Dependência | Tipo | Status | Impacto se bloqueado |
|---|---|---|---|
| Conta e registro de imagens disponíveis | Externa | Disponível | Bloqueia o Milestone 3; os 1 e 2 seguem |

## 8. Referências

- `docs/runbook-deploy.md` — procedimento de build e publicação, e o registro dos modos de falha citados (Problemas 5, 8, 9 e 10)
- `.claude/skills/dockerizar/SKILL.md` — convenções do time para containerização e o critério de "validado, não só gerado"

## 9. Registro de Decisões

- **2026-08-13:** O ambiente local terá persistência de dados e o cluster não. Motivo: localmente a perda de dado atrapalha o aprendizado; no cluster a perda é o conteúdo da aula.
- **2026-08-13:** O boot resiliente vira o padrão, com chave para restaurar o comportamento antigo. Motivo: robustez sem descartar um modo de falha que o material já usa como exemplo.
- **2026-08-13:** A prontidão passa a considerar o banco, mas a verificação de "processo vivo" não. Motivo: banco lento não deve causar reinício do processo — reiniciar não conserta banco lento.
- **2026-08-13:** Ambiente com recarga automática ficou fora do escopo. Motivo: exigiria um segundo desenho de imagem e não serve à promessa central de reprodutibilidade.
- **2026-08-13:** `depends_on` vazio. Motivo: é a primeira feature do fluxo; nenhuma outra precede.
- **2026-08-13:** PRD escrito de forma retroativa, após a implementação e validação da feature. Motivo: formalizar o raciocínio de produto que guiou a entrega para que os PRDs seguintes possam referenciá-lo.
