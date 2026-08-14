## Purpose

Garante que o ambiente de nuvem onde o portal roda seja criado inteiramente a partir do código do
repositório, com acesso administrativo restrito por padrão, e que seja possível encerrá-lo com a
certeza de que nenhum recurso continua sendo cobrado.

## ADDED Requirements

### Requirement: Provisionar o ambiente a partir do código

O ambiente DEVE ser criado a partir do código do repositório, e o mesmo código aplicado duas vezes
DEVE produzir o mesmo ambiente. DEVE ser possível pré-visualizar tudo o que será criado sem criar
nada e sem custo. O código DEVE ser organizado de modo que o ambiente apenas componha peças
reutilizáveis próprias, sem descrever recursos diretamente. Nenhuma peça de terceiros não auditada
DEVE ser usada na composição. Nenhum segredo DEVE ser versionado no repositório. Cada ambiente DEVE
ser um diretório próprio com estado próprio; alternância de ambiente por comando NÃO DEVE ser
usada.

#### Scenario: Pré-visualização não altera nada

- **WHEN** a pré-visualização do ambiente é executada
- **THEN** a lista completa de recursos a criar é apresentada e nenhum recurso é criado ou alterado

#### Scenario: Convenções verificadas automaticamente

- **WHEN** a verificação automatizada de convenções do repositório é executada
- **THEN** ela confirma que a composição referencia apenas peças próprias do repositório e que não
  há alternância de ambiente por comando, falhando com mensagem explícita caso contrário

#### Scenario: Credencial ausente ou expirada

- **WHEN** a operação é executada sem credencial válida
- **THEN** ela falha com erro explícito antes de tentar criar qualquer recurso

#### Scenario: Aplicação interrompida no meio

- **WHEN** a aplicação é interrompida e reexecutada
- **THEN** ela continua de onde parou, sem duplicar o que já foi criado

#### Scenario: Registro de estado corrompido

- **WHEN** o registro de estado do ambiente é corrompido
- **THEN** é possível recuperar a versão anterior do registro, porque ele é versionado

### Requirement: Isolar a rede e manter as máquinas fora do alcance direto da internet

As máquinas do cluster DEVEM ficar em rede privada e NÃO DEVEM aceitar conexão iniciada de fora,
mas DEVEM conseguir sair para a internet para obter imagens e atualizações. O ambiente DEVE ocupar
no mínimo duas zonas de disponibilidade. A rede DEVE estar marcada de modo que o balanceador de
tráfego externo seja criado automaticamente na parte pública quando o serviço for publicado. A
quantidade de pontos de saída para a internet DEVE ser um valor configurável, não uma constante.

#### Scenario: Máquinas inacessíveis de fora

- **WHEN** o ambiente provisionado é inspecionado
- **THEN** as máquinas do cluster estão em rede privada, sem endereço público e sem aceitar conexão
  iniciada de fora

#### Scenario: Mínimo de zonas de disponibilidade

- **WHEN** o ambiente é pré-visualizado com menos zonas do que o mínimo exigido
- **THEN** a operação falha na validação, antes de criar qualquer recurso

#### Scenario: Rede marcada para descoberta pelo cluster

- **WHEN** a rede pública provisionada é inspecionada
- **THEN** ela carrega as marcações que permitem ao cluster criar o balanceador externo

Nota: sem essas marcações o serviço externo fica pendente indefinidamente, sem mensagem de erro
útil — por isso a verificação é explícita.

### Requirement: Restringir o acesso administrativo ao cluster

A lista de endereços autorizados no acesso administrativo ao cluster DEVE ser obrigatória e NÃO
DEVE possuir valor padrão: esquecer de informá-la DEVE interromper a operação em vez de assumir um
padrão permissivo. Um valor que autorize a internet inteira DEVE ser recusado. A lista NÃO DEVE ser
versionada no repositório, e DEVE existir um modelo versionado indicando como preenchê-la.

#### Scenario: Lista não informada

- **WHEN** a operação é executada sem informar a lista de endereços autorizados
- **THEN** a operação para e pede o valor, sem criar nada

#### Scenario: Tentativa de autorizar a internet inteira

- **WHEN** a lista informada contém um valor que autoriza a internet inteira
- **THEN** a operação é recusada na validação, com mensagem explicando a razão

#### Scenario: Lista fora do repositório, com modelo versionado

- **WHEN** os arquivos versionados do ambiente são inspecionados
- **THEN** nenhum deles contém a lista de endereços autorizados, e existe um modelo versionado
  documentando como preenchê-la

#### Scenario: Endereço público de quem opera muda

- **WHEN** o endereço público de quem opera muda depois de o ambiente estar criado
- **THEN** o acesso administrativo passa a expirar por tempo limite, e a correção documentada é
  atualizar a lista e reaplicar

### Requirement: Encerrar o ambiente sem deixar recurso cobrável

O encerramento DEVE seguir uma ordem obrigatória: os objetos criados pelo cluster saem antes da
infraestrutura que os sustenta. DEVE existir um modo de verificação que apenas relate o que ainda
está de pé, sem apagar nada. Ao final, DEVE ser possível confirmar que nenhum recurso cobrável
permaneceu. O registro de imagens DEVE ser removido em etapa própria, por não pertencer a este
provisionamento. O procedimento DEVE fornecer previamente todo valor obrigatório, para não travar
aguardando entrada.

#### Scenario: Modo de verificação é somente leitura

- **WHEN** o modo de verificação do encerramento é executado
- **THEN** ele relata o que ainda está de pé e não altera nem apaga nenhum recurso

#### Scenario: Balanceador removido antes da infraestrutura

- **WHEN** o encerramento é executado com um balanceador criado pelo cluster ainda existindo
- **THEN** o procedimento remove os objetos do cluster e aguarda a liberação do balanceador antes
  de destruir a infraestrutura; se a liberação não ocorrer, ele para e alerta em vez de prosseguir

#### Scenario: Conta sem recurso cobrável ao final

- **WHEN** o encerramento termina e a conta é consultada
- **THEN** não permanece cluster, rede, ponto de saída, endereço fixo, máquina, balanceador, disco
  nem registro de imagens

#### Scenario: Encerramento interrompido no meio

- **WHEN** o encerramento é interrompido e reexecutado
- **THEN** ele continua de onde parou
