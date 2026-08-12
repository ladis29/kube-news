# AWS

Confirme a versão atual antes de escrever: `scripts/versao-provider.sh aws`.

## Provider

Configurado **só no ambiente**, nunca dentro de um módulo:

```hcl
# environments/prod/providers.tf
provider "aws" {
  region = var.region

  default_tags {
    tags = local.tags
  }
}
```

`default_tags` aplica as tags a tudo que o provider criar — use e pare de repetir `tags =`
em cada recurso (ainda vale usar `merge(var.tags, { Name = ... })` onde o `Name` importa).

## Autenticação

Nunca `access_key`/`secret_key` no `.tf`. Em ordem de preferência:

1. **OIDC / IAM role** no CI (GitHub Actions → `role_to_assume`) — sem credencial de longa duração.
2. **IAM role** na máquina/instância.
3. **Perfil local**: `AWS_PROFILE=acme-prod terraform plan`, ou `profile = var.aws_profile`.

Para múltiplas contas, `assume_role` no provider do ambiente:

```hcl
provider "aws" {
  region = var.region

  assume_role {
    role_arn = var.deploy_role_arn
  }
}
```

## Na major 6.x

- Recursos aceitam o argumento **`region`** individualmente — dá para criar um recurso em
  outra região sem declarar `provider` com `alias`. Continue usando alias quando a diferença
  for de **conta** ou de credencial.
- Antes de subir de major, leia o guia de upgrade do registry
  (`/providers/hashicorp/aws/latest/docs/guides/version-N-upgrade`) e rode `plan` fora de prod.

## Nomes e tags

```hcl
locals {
  name = "${var.project}-${var.environment}" # kube-news-prod

  tags = {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "terraform"
    Owner       = var.owner
  }
}
```

Nome de S3 bucket é global — sufixe com conta ou região
(`"${local.name}-assets-${data.aws_caller_identity.current.account_id}"`).

## Recursos frequentes

| Necessidade | Recursos principais |
|---|---|
| Rede | `aws_vpc`, `aws_subnet`, `aws_internet_gateway`, `aws_nat_gateway`, `aws_route_table`, `aws_route_table_association`, `aws_security_group` |
| Banco | `aws_db_subnet_group`, `aws_db_instance` (ou `aws_rds_cluster` para Aurora), `aws_security_group_rule` |
| Container | `aws_ecs_cluster`, `aws_ecs_task_definition`, `aws_ecs_service`, `aws_lb`, `aws_lb_target_group`, `aws_lb_listener`, `aws_ecr_repository` |
| Kubernetes | `aws_eks_cluster`, `aws_eks_node_group`, `aws_iam_role`, `aws_iam_role_policy_attachment` |
| Segredo | `aws_secretsmanager_secret`, `aws_secretsmanager_secret_version`, `aws_ssm_parameter` |
| Observabilidade | `aws_cloudwatch_log_group`, `aws_cloudwatch_metric_alarm` |

## Pegadinhas

- **Senha de banco**: `aws_db_instance.password` vai para o state. Prefira
  `manage_master_user_password = true` (Secrets Manager gerenciado pela AWS) — a senha nunca
  passa pelo Terraform.
- **`aws_security_group_rule` vs regras inline**: não misture os dois no mesmo SG; eles
  brigam e o Terraform fica revertendo um ao outro. Escolha um estilo por SG.
- **`skip_final_snapshot`**: `true` em dev economiza tempo; em prod, deixe `false` e defina
  `final_snapshot_identifier`, senão um `destroy` acidental leva o banco junto.
- **`deletion_protection = true`** em recursos de prod (RDS, LB) — barreira barata contra
  `destroy` errado.
