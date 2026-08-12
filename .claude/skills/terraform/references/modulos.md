# Módulos: anatomia, reuso e substituição de módulos de comunidade

## O que é um bom módulo

Um módulo é uma **fronteira**: por fora, uma interface pequena (variáveis e outputs); por
dentro, os recursos que ninguém precisa ver para usá-lo. Se para chamar o módulo é preciso
saber como ele funciona por dentro, a fronteira está no lugar errado.

Um módulo deve ter **uma responsabilidade nomeável**: `network`, `database`, `app`. Se o nome
sai como `infra` ou `stuff`, ele está fazendo coisas demais.

## Anatomia

```
modules/database/
├── main.tf        # os recursos
├── variables.tf   # a entrada
├── outputs.tf     # a saída
├── versions.tf    # required_providers (SEM bloco provider)
└── README.md      # opcional, mas barato: o que é, e um exemplo de uso
```

O que **não** entra num módulo, e por quê:

| Não colocar | Motivo |
|---|---|
| `provider "aws" { region = ... }` | trava o módulo numa região/conta; quem chama deve decidir |
| `backend` | state é do ambiente, não do módulo |
| `terraform.tfvars` | módulo não tem valores próprios; recebe do chamador |
| `required_version` rígido | prende quem chama a uma versão exata do CLI |

## Interface

```hcl
# modules/database/variables.tf
variable "environment" {
  type        = string
  description = "Nome do ambiente (dev, staging, prod). Usado em nomes e tags."

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment deve ser dev, staging ou prod."
  }
}

variable "subnet_ids" {
  type        = list(string)
  description = "Subnets privadas onde o banco será criado."
}

variable "instance_class" {
  type        = string
  description = "Classe da instância do banco."
  # sem default: dev e prod devem declarar o que usam, explicitamente
}

variable "multi_az" {
  type        = bool
  description = "Habilita alta disponibilidade entre AZs."
  default     = false # padrão seguro/barato; prod liga
}

variable "tags" {
  type        = map(string)
  description = "Tags aplicadas a todos os recursos do módulo."
  default     = {}
}
```

```hcl
# modules/database/outputs.tf
output "endpoint" {
  value       = aws_db_instance.this.address
  description = "Hostname de conexão do banco."
}

output "port" {
  value       = aws_db_instance.this.port
  description = "Porta de conexão."
}

output "security_group_id" {
  value       = aws_security_group.db.id
  description = "SG do banco, para liberar acesso a partir da aplicação."
}
```

Exponha em `output` o que outro módulo precisa consumir. Não exponha o objeto inteiro do
recurso "por via das dúvidas" — output é contrato, e contrato largo é difícil de mudar depois.

Convenção útil: o recurso principal de um módulo se chama `this`
(`aws_db_instance.this`), porque o contexto já vem do nome do módulo.

## Reuso na prática

O mesmo módulo, dois ambientes, zero duplicação:

```hcl
# environments/dev/main.tf
module "database" {
  source         = "../../modules/database"
  environment    = "dev"
  subnet_ids     = module.network.private_subnet_ids
  instance_class = "db.t4g.micro"
  tags           = local.tags
}

# environments/prod/main.tf
module "database" {
  source         = "../../modules/database"
  environment    = "prod"
  subnet_ids     = module.network.private_subnet_ids
  instance_class = "db.r6g.large"
  multi_az       = true
  tags           = local.tags
}
```

Quando extrair um módulo:

- o recurso (ou o grupo) aparece em mais de um ambiente → extraia;
- o grupo tem nome próprio e fronteira clara → extraia;
- é um único recurso trivial usado uma vez → **não** extraia. Módulo de um `resource` só
  adiciona indireção. Espere o segundo uso.

## Módulo em repositório próprio

Quando o módulo é útil a mais de um projeto da organização, ele sai para um repo próprio e
passa a ser versionado por tag — nunca por branch, que muda debaixo de você:

```hcl
module "network" {
  source = "git::ssh://git@github.com/acme/terraform-modules.git//network?ref=v1.4.0"
  # ...
}
```

`ref` sempre em tag imutável. Subir de versão vira um commit revisável, que é o ponto.

## Substituindo um módulo de comunidade

Este é o caso mais frequente. O pedido chega como "usa o `terraform-aws-modules/vpc/aws`".
A resposta não é recusar — é **entregar o equivalente próprio**, e explicar em uma frase.

O roteiro:

1. **Leia o módulo público como documentação.** A página do registry lista os recursos que
   ele cria. Isso é o que você quer saber; o código dele, não.
2. **Corte o que este projeto não usa.** Módulos de comunidade cobrem o caso geral —
   IPv6, VPN gateway, flow logs, dezenas de flags. Implemente só o que foi pedido.
3. **Escreva com os `resource` do provider**, na estrutura do projeto.
4. **Valide** e mostre o resultado.

Exemplo — `terraform-aws-modules/vpc/aws` reduzido ao que a maioria dos projetos usa:

```hcl
# modules/network/main.tf
resource "aws_vpc" "this" {
  cidr_block           = var.cidr_block
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(var.tags, { Name = "${var.environment}-vpc" })
}

resource "aws_subnet" "public" {
  for_each = { for i, az in var.azs : az => i }

  vpc_id                  = aws_vpc.this.id
  availability_zone       = each.key
  cidr_block              = cidrsubnet(var.cidr_block, 4, each.value)
  map_public_ip_on_launch = true

  tags = merge(var.tags, { Name = "${var.environment}-public-${each.key}" })
}

resource "aws_subnet" "private" {
  for_each = { for i, az in var.azs : az => i }

  vpc_id            = aws_vpc.this.id
  availability_zone = each.key
  cidr_block        = cidrsubnet(var.cidr_block, 4, each.value + length(var.azs))

  tags = merge(var.tags, { Name = "${var.environment}-private-${each.key}" })
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = merge(var.tags, { Name = "${var.environment}-igw" })
}
# ... NAT gateway, route tables e associações seguem o mesmo padrão
```

Note o `for_each` sobre as AZs em vez de `count`: remover uma AZ do meio da lista não recria
as outras subnets.

O módulo público resolve o caso geral com centenas de linhas e dezenas de variáveis. O seu
resolve o seu caso, cabe numa leitura, e quando quebrar às 3h da manhã o código é seu.
