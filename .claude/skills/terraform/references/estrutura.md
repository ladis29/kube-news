# Estrutura de projeto, ambientes e state

## Layout canônico

```
terraform/
├── modules/                    # todo o "como" mora aqui
│   ├── network/
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   ├── outputs.tf
│   │   └── versions.tf         # só required_providers, sem provider configurado
│   ├── database/
│   └── app/
├── environments/               # todo o "quanto/onde" mora aqui
│   ├── dev/
│   │   ├── main.tf             # só blocos module
│   │   ├── variables.tf
│   │   ├── outputs.tf
│   │   ├── providers.tf        # provider configurado (região, perfil)
│   │   ├── versions.tf         # required_version + required_providers
│   │   ├── backend.tf          # state DESTE ambiente
│   │   ├── terraform.tfvars    # valores deste ambiente (sem segredo)
│   │   └── .terraform.lock.hcl # VERSIONADO
│   ├── staging/
│   └── prod/
└── global/                     # opcional: recursos únicos e compartilhados
    └── dns/                    #   (zona DNS, registry de imagem, org/IAM)
```

Se o repositório já tem outro layout coerente, respeite-o e siga a mesma lógica —
o que não se negocia é a separação módulo/ambiente e um state por ambiente.

## O ambiente é composição, não implementação

`environments/prod/main.tf` deve caber numa tela:

```hcl
module "network" {
  source = "../../modules/network"

  environment = var.environment
  cidr_block  = var.cidr_block
  azs         = var.azs
  tags        = local.tags
}

module "database" {
  source = "../../modules/database"

  environment    = var.environment
  subnet_ids     = module.network.private_subnet_ids
  instance_class = var.db_instance_class
  multi_az       = var.db_multi_az
  tags           = local.tags
}
```

A diferença entre dev e prod vive só nos `.tfvars`:

```hcl
# environments/dev/terraform.tfvars
environment       = "dev"
cidr_block        = "10.10.0.0/16"
db_instance_class = "db.t4g.micro"
db_multi_az       = false

# environments/prod/terraform.tfvars
environment       = "prod"
cidr_block        = "10.30.0.0/16"
db_instance_class = "db.r6g.large"
db_multi_az       = true
```

É isso que substitui `terraform.workspace == "prod" ? ... : ...`: a diferença fica visível
num diff de duas linhas em vez de escondida numa condicional.

## Backend por ambiente

Cada ambiente aponta para uma chave de state distinta. Nunca compartilhe a mesma `key`.

```hcl
# environments/prod/backend.tf — AWS
terraform {
  backend "s3" {
    bucket       = "acme-tfstate"
    key          = "kube-news/prod/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true # lock nativo do S3; dispensa a tabela DynamoDB
  }
}
```

```hcl
# Azure
terraform {
  backend "azurerm" {
    resource_group_name  = "rg-tfstate"
    storage_account_name = "sttfstateacme"
    container_name       = "tfstate"
    key                  = "kube-news/prod.tfstate"
  }
}
```

```hcl
# GCP
terraform {
  backend "gcs" {
    bucket = "acme-tfstate"
    prefix = "kube-news/prod"
  }
}
```

O bucket/conta de state em geral é criado **fora** deste código (bootstrap manual ou um
`global/` com state local versionado à parte) — ele precisa existir antes do primeiro `init`.

Regras de ouro do state: versionamento ativado no bucket, criptografia em repouso, acesso
restrito (o state guarda valores de recursos, inclusive alguns sensíveis) e **nunca** editado
à mão.

## Versionar ou não

```gitignore
# .gitignore
.terraform/
*.tfstate
*.tfstate.*
crash.log
override.tf
override.tf.json
*_override.tf
.terraformrc
terraform.rc
```

- **Versione** `.terraform.lock.hcl` — é ele que garante que CI e máquina local usam a mesma
  build do provider. Gere para as plataformas do time:
  `terraform providers lock -platform=linux_amd64 -platform=darwin_arm64`
- **Versione** `terraform.tfvars` **sem segredo** (tamanhos, CIDRs, contagens). Segredo entra
  por `TF_VAR_db_password` ou secret manager, nunca em arquivo.
- **Nunca** versione `*.tfstate` — ele contém valores de recursos e é reescrito a cada apply.

## Adicionar um ambiente novo

1. `cp -r environments/staging environments/qa` (copia a composição, não recursos).
2. Ajuste `backend.tf`: `key` nova e exclusiva.
3. Ajuste `terraform.tfvars`: nome do ambiente e dimensionamento.
4. `terraform init` + `terraform validate` + `terraform plan` no diretório novo.

Se copiar exigiu editar `main.tf`, é sinal de que falta parametrizar um módulo — corrija lá,
não no ambiente.

## Migrar de workspaces para pastas

Quando encontrar um projeto usando `terraform workspace`, o roteiro é:

1. **Inventário**: `terraform workspace list` e, para cada um, `terraform state pull > backup-<ws>.tfstate`.
   Backup antes de qualquer coisa.
2. **Crie as pastas** `environments/<ws>/` com a mesma composição, e mova o que hoje é
   `resource` para `modules/`.
3. **Elimine as condicionais**: cada `terraform.workspace == "x" ? a : b` vira uma variável
   com valor diferente por `.tfvars`. Este é o passo que dá o valor real da migração.
4. **Aponte o backend** de cada pasta para uma `key` nova.
5. **Migre o state** sem recriar recurso nenhum: no diretório novo,
   `terraform init` e depois `terraform state push backup-<ws>.tfstate` — ou, se o endereçamento
   dos recursos mudou por causa da modularização, use `terraform state mv` / blocos `moved`
   para reapontar cada endereço antigo (`aws_db_instance.main`) para o novo
   (`module.database.aws_db_instance.main`).
6. **Prove**: `terraform plan` em cada ambiente tem que dar **"No changes"**. Plano com
   `create`/`destroy` significa que o state não foi migrado corretamente — pare e corrija
   antes de aplicar.
7. Só depois: `terraform workspace delete` dos antigos.

O passo 6 não é opcional. É a diferença entre migração e incidente.
