# Azure (azurerm)

Confirme a versão atual antes de escrever: `scripts/versao-provider.sh azurerm`.

## Provider

```hcl
# environments/prod/providers.tf
provider "azurerm" {
  subscription_id = var.subscription_id # obrigatório desde a 4.x

  features {
    resource_group {
      prevent_deletion_if_contains_resources = true
    }
  }
}
```

O bloco `features {}` é obrigatório mesmo vazio. `subscription_id` pode vir da variável de
ambiente `ARM_SUBSCRIPTION_ID` — o que é preferível, para não fixar a assinatura no código.

## Autenticação

Nunca client secret no `.tf`. Em ordem de preferência:

1. **OIDC / workload identity federation** no CI (`ARM_USE_OIDC=true`).
2. **Managed identity** na máquina (`ARM_USE_MSI=true`).
3. **`az login`** local — o provider usa a sessão do Azure CLI.

Service principal com secret, se inevitável, só via `ARM_CLIENT_ID` / `ARM_CLIENT_SECRET` /
`ARM_TENANT_ID` no ambiente.

## Na major 5.x

- **`resource_provider_registrations`** passou a ter default `none` (antes `legacy`). Se o
  `apply` falhar com "resource provider not registered", registre o provider na assinatura ou
  declare explicitamente:
  `provider "azurerm" { resource_provider_registrations = "core" ... }`.
- **`address_space` virou Set** (não ordenado) em `azurerm_virtual_network` — referência por
  índice (`address_space[0]`) não funciona mais.
- Há **validação preflight opcional**, que checa política e quota já no `plan`.
- Vários atributos `*_disabled` foram removidos em favor dos `*_enabled`. Ao subir de major,
  leia o guia de upgrade do registry e rode `plan` fora de prod.

## Nomes e tags

Azure tem limites de nome apertados e específicos por recurso (storage account: 3–24
caracteres, só minúsculas e dígitos, único globalmente). Padronize com `locals`:

```hcl
locals {
  name = "${var.project}-${var.environment}"          # kube-news-prod
  sa   = lower(replace("${var.project}${var.environment}", "-", "")) # kubenewsprod

  tags = {
    project    = var.project
    environment = var.environment
    managed_by = "terraform"
  }
}
```

Cada recurso aceita `tags = local.tags` — não existe `default_tags` como na AWS, então passe
o mapa via variável do módulo.

## Recursos frequentes

| Necessidade | Recursos principais |
|---|---|
| Base | `azurerm_resource_group` |
| Rede | `azurerm_virtual_network`, `azurerm_subnet`, `azurerm_network_security_group`, `azurerm_subnet_network_security_group_association` |
| Banco | `azurerm_postgresql_flexible_server`, `azurerm_postgresql_flexible_server_database`, `azurerm_postgresql_flexible_server_firewall_rule` |
| Container | `azurerm_container_registry`, `azurerm_container_app_environment`, `azurerm_container_app` |
| Kubernetes | `azurerm_kubernetes_cluster`, `azurerm_kubernetes_cluster_node_pool` |
| Segredo | `azurerm_key_vault`, `azurerm_key_vault_secret` |
| Observabilidade | `azurerm_log_analytics_workspace`, `azurerm_monitor_diagnostic_setting` |

## Pegadinhas

- **Resource group é fronteira de destruição**: apagar o RG apaga tudo dentro. Um RG por
  ambiente, e `prevent_deletion_if_contains_resources = true` ligado.
- **Subnet vs `azurerm_subnet` inline na vnet**: não declare os dois; gera drift infinito.
- **`lifecycle { prevent_destroy = true }`** em banco e Key Vault de prod.
- Key Vault tem **soft delete**: recriar com o mesmo nome logo após destruir falha até o
  purge. Nomeie com sufixo previsível quando precisar recriar.
