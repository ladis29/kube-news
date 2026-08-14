## Purpose

Garante que o portal e seu banco sejam publicados no cluster a partir de uma declaração única e
legível, que o cluster distinga "está vivo" de "pode receber tráfego", que a credencial do banco
nunca seja sobrescrita por uma publicação de rotina, e que a versão no ar seja identificável e
reversível.

## ADDED Requirements

### Requirement: Publicar portal e banco a partir de uma declaração única

Uma única declaração DEVE criar o espaço isolado, a configuração, o banco e o portal. Todo objeto
DEVE declarar explicitamente em qual espaço isolado vive. Todo componente, inclusive os de
inicialização, DEVE declarar o consumo que reserva e o teto que não ultrapassa. O portal DEVE subir
com mais de uma réplica. A versão da imagem DEVE ser fixa; referência móvel NÃO DEVE ser aceita. A
declaração DEVE poder ser validada contra o cluster antes de ser aplicada.

#### Scenario: Validação prévia contra o cluster

- **WHEN** a declaração é validada contra o cluster antes da aplicação, com o espaço isolado já
  existente
- **THEN** todos os objetos passam na validação

#### Scenario: Réplicas sobem prontas e sem reinícios

- **WHEN** a declaração é aplicada
- **THEN** todas as réplicas atingem estado pronto e o contador de reinícios permanece em zero

#### Scenario: Artigo criado aparece na página inicial

- **WHEN** um artigo é criado pela API do portal publicado no cluster
- **THEN** ele é listado na página inicial

#### Scenario: Todo objeto declara espaço isolado e todo componente declara consumo

- **WHEN** a declaração é inspecionada
- **THEN** nenhum objeto está sem espaço isolado declarado e nenhum componente está sem consumo
  reservado e teto declarados

#### Scenario: Banco ainda não pronto quando o portal sobe

- **WHEN** uma réplica do portal é criada com o banco indisponível
- **THEN** ela aguarda antes de iniciar a aplicação, sem entrar em ciclo de reinício

#### Scenario: Versão de imagem inexistente no registro

- **WHEN** a declaração referencia uma versão de imagem que não existe no registro
- **THEN** as réplicas não sobem e o erro indica falha ao obter a imagem

### Requirement: Distinguir "está vivo" de "pode receber tráfego"

A verificação de "está vivo" NÃO DEVE consultar o banco nem qualquer dependência externa. A
verificação de "pode receber tráfego" DEVE consultar o banco e ser mais rigorosa e mais frequente.
DEVE existir uma verificação específica do período de inicialização, que impeça o portal de ser
reiniciado enquanto ainda está subindo. A mesma distinção DEVE valer para o banco: aceitar conexão
é diferente de executar consulta com o usuário da aplicação.

#### Scenario: Banco cai com o portal já publicado

- **WHEN** o banco é parado com o portal publicado e estável
- **THEN** as réplicas saem do conjunto que recebe tráfego e o contador de reinícios não muda

#### Scenario: Banco retorna

- **WHEN** o banco volta a responder
- **THEN** as réplicas voltam a receber tráfego sozinhas, sem intervenção

#### Scenario: Inicialização mais demorada que o previsto

- **WHEN** a inicialização do portal demora mais que o intervalo normal de verificação
- **THEN** a verificação do período de inicialização impede o reinício e a subida conclui

#### Scenario: Alvos das verificações são distintos

- **WHEN** a declaração é inspecionada
- **THEN** a verificação de "está vivo" e a de "pode receber tráfego" apontam para endpoints
  distintos, e apenas a segunda depende do banco

### Requirement: Manter configuração e credencial fora da declaração do deploy

Nenhum valor de configuração DEVE ser escrito diretamente na declaração do portal. A credencial do
banco DEVE ser criada por procedimento próprio antes da primeira publicação, e uma publicação de
rotina NÃO DEVE alterá-la. DEVE existir um modelo versionado da credencial, documentado como não
aplicável. Um valor usado por dois componentes DEVE ser declarado uma única vez e referenciado
pelos dois. Alterar a configuração DEVE provocar uma nova publicação das réplicas.

#### Scenario: Publicação de rotina não altera a credencial

- **WHEN** a declaração é aplicada novamente com a credencial real já criada
- **THEN** a credencial permanece a real, sem ser substituída por valor de exemplo

#### Scenario: Credencial ausente no momento da publicação

- **WHEN** a declaração é aplicada sem a credencial criada previamente
- **THEN** as réplicas não iniciam, com erro de configuração de container

#### Scenario: Configuração alterada provoca nova publicação

- **WHEN** um valor de configuração é alterado e a declaração é aplicada
- **THEN** as réplicas são republicadas e passam a rodar com o valor novo

#### Scenario: Troca de senha aplicada na ordem errada

- **WHEN** a senha é trocada e apenas o portal é reiniciado
- **THEN** a falha permanece, porque o banco mantém a senha gravada na primeira inicialização; a
  ordem documentada exige reiniciar o banco antes do portal

### Requirement: Expor o portal na internet com o tipo certo de balanceador

O portal DEVE ser o único serviço exposto para fora, e o banco DEVE ser alcançável apenas de dentro
do cluster. A tecnologia do balanceador DEVE ser declarada explicitamente desde a criação do
serviço. O tráfego DEVE ser distribuído entre as réplicas prontas.

#### Scenario: Balanceador criado é do tipo declarado

- **WHEN** o tipo do balanceador provisionado é consultado na nuvem, e não apenas no cluster
- **THEN** ele é do tipo declarado, e não do tipo legado padrão

Nota: um balanceador do tipo legado responde normalmente, o que faz tudo parecer correto — só a
consulta à nuvem revela.

#### Scenario: Tráfego alterna entre as réplicas prontas

- **WHEN** requisições repetidas são feitas pelo endereço público
- **THEN** elas são atendidas por réplicas distintas

#### Scenario: Banco não exposto para fora

- **WHEN** os serviços publicados são inspecionados
- **THEN** apenas o portal possui endereço externo; o banco é alcançável somente de dentro do
  cluster

#### Scenario: Endereço acessado logo após a criação

- **WHEN** o endereço público é acessado imediatamente após a criação do serviço
- **THEN** a falha por tempo limite é esperada e não indica erro; o endereço passa a aceitar
  tráfego após alguns minutos

### Requirement: Identificar e reverter a versão publicada

A versão em execução DEVE ser identificável a partir dos próprios objetos publicados, e DEVE ser
possível voltar para a publicação anterior. Trocar a versão DEVE exigir atualizar tanto a
referência da imagem quanto a marcação de versão dos objetos. A marcação de versão NÃO DEVE
participar do critério que associa o serviço às réplicas, porque esse critério é imutável.

#### Scenario: Marcação de versão fora do critério de associação

- **WHEN** a declaração é inspecionada
- **THEN** a marcação de versão aparece nas etiquetas dos objetos, mas não no critério de
  associação entre serviço e réplicas

#### Scenario: Reversão para a publicação anterior

- **WHEN** uma publicação ruim é revertida
- **THEN** as réplicas voltam a rodar a versão de imagem anterior, porque a referência é fixa

#### Scenario: Versão declarada bate com a versão em execução

- **WHEN** a referência da imagem é atualizada para uma versão nova
- **THEN** a marcação de versão dos objetos é atualizada junto, de modo que a informação de "o que
  está no ar" corresponda à imagem em execução
