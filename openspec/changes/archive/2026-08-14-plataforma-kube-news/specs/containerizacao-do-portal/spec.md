## Purpose

Garante que o portal kube-news suba de forma reprodutível em qualquer máquina com Docker, a partir
de uma imagem enxuta e versionada que é a mesma usada no cluster, e que ele sobreviva ao banco
indisponível sem perder o modo de falha didático que o material usa como aula.

## ADDED Requirements

### Requirement: Subir o ambiente completo com um comando

O sistema DEVE subir aplicação e banco de dados juntos e já conectados a partir de um único
comando, sem exigir instalação de runtime ou de banco na máquina hospedeira. A aplicação NÃO DEVE
começar a receber tráfego antes de o banco aceitar conexão — "iniciado" não basta. Os dados criados
no ambiente local DEVEM sobreviver ao reinício dos containers. Nenhum serviço além dos que o portal
efetivamente usa DEVE ser criado.

#### Scenario: Ambiente sobe saudável com um comando

- **WHEN** o comando único de subida é executado em uma máquina que só tem Docker
- **THEN** os serviços de aplicação e de banco atingem estado saudável, sem passo manual adicional

#### Scenario: Banco ainda inicializando quando a aplicação sobe

- **WHEN** a aplicação é iniciada enquanto o banco ainda está inicializando
- **THEN** a aplicação aguarda e conecta assim que o banco fica pronto, sem intervenção

#### Scenario: Dados sobrevivem ao reinício do banco

- **WHEN** um artigo é criado e em seguida o banco é reiniciado no ambiente local
- **THEN** o artigo continua listado na página inicial

#### Scenario: Postgres já rodando na máquina hospedeira

- **WHEN** existe um PostgreSQL escutando na porta padrão da máquina hospedeira
- **THEN** o ambiente sobe sem conflito, porque a porta do banco do ambiente não é publicada no
  hospedeiro

### Requirement: Imagem de execução enxuta e sem privilégio administrativo

A imagem publicada DEVE conter apenas o necessário para executar: sem ferramentas de construção e
sem dependências de desenvolvimento. O processo do portal NÃO DEVE executar como administrador
dentro do container. A imagem DEVE declarar um mecanismo próprio de verificação de saúde. O
conteúdo estático e as páginas DEVEM ser servidos corretamente a partir da imagem. O processo DEVE
encerrar imediatamente ao receber o sinal de término, sem esperar tempo limite.

#### Scenario: Conteúdo estático servido a partir da imagem

- **WHEN** um arquivo de CSS e uma imagem estática são requisitados ao portal em execução no
  container
- **THEN** ambos são retornados com sucesso

Nota: esta é a falha silenciosa do diretório de trabalho mal configurado — o portal responde e a
verificação de saúde passa, mas entrega páginas sem CSS. Só a verificação explícita revela.

#### Scenario: Processo não roda como administrador

- **WHEN** o container em execução é inspecionado
- **THEN** o processo do portal pertence a um usuário sem privilégio administrativo

#### Scenario: Dependências do hospedeiro não vazam para a imagem

- **WHEN** a imagem é construída em uma máquina que possui dependências instaladas localmente no
  diretório do projeto
- **THEN** essas dependências são ignoradas na construção, e a imagem contém apenas o que foi
  instalado dentro dela

#### Scenario: Encerramento imediato

- **WHEN** o container recebe o sinal de término
- **THEN** o processo encerra imediatamente, sem consumir o tempo limite de espera

### Requirement: Sobreviver ao banco indisponível sem perder o modo de falha didático

Sem banco disponível, o portal DEVE permanecer em execução e tentar reconectar com intervalo
crescente entre tentativas, indefinidamente — desistir é decisão de quem orquestra, não da
aplicação. Enquanto o banco não responde, o portal NÃO DEVE se declarar pronto para receber
tráfego. A verificação de "processo vivo" e a de "pronto para tráfego" DEVEM ser perguntas
distintas, respondidas por endpoints distintos, e a de "processo vivo" NÃO DEVE consultar o banco.
DEVE existir uma chave de configuração que restaure o comportamento antigo de encerrar o processo
no boot sem banco.

#### Scenario: Boot sem banco disponível

- **WHEN** o portal é iniciado sem nenhum banco alcançável
- **THEN** o processo permanece em execução, registrando tentativas com intervalo crescente, e
  conecta assim que o banco sobe

#### Scenario: Banco cai depois da subida

- **WHEN** o banco é parado com o portal já em execução
- **THEN** o portal continua vivo e deixa de se declarar pronto

#### Scenario: Banco retorna

- **WHEN** o banco volta a responder
- **THEN** o portal volta a se declarar pronto sem intervenção

#### Scenario: Chave de comportamento antigo ativada

- **WHEN** o portal é iniciado sem banco e com a chave de comportamento antigo ativada
- **THEN** o processo encerra no boot, reproduzindo o modo de falha documentado

### Requirement: Publicar versão rastreável e não sobrescrevível

Cada publicação DEVE usar uma versão nova, no padrão sequencial adotado pelo projeto, e uma versão
já publicada NÃO DEVE poder ser sobrescrita. A construção DEVE fixar explicitamente a arquitetura
das máquinas de destino. O registro de imagens DEVE sobreviver à destruição do ambiente de
execução. Referência de imagem móvel NÃO DEVE ser usada.

#### Scenario: Tentativa de republicar uma versão existente

- **WHEN** uma publicação usa uma versão já publicada
- **THEN** o registro recusa a publicação, e a correção é publicar uma versão nova

#### Scenario: Arquitetura fixada na construção

- **WHEN** a imagem é construída seguindo o procedimento padrão, em qualquer arquitetura de máquina
- **THEN** a imagem resultante é da arquitetura das máquinas de destino e inicia sem erro de
  formato executável

#### Scenario: Registro sobrevive ao encerramento do ambiente

- **WHEN** o ambiente de execução é destruído
- **THEN** o registro de imagens permanece, sendo removido apenas por etapa própria
