# GCP (google)

Confirme a versão atual antes de escrever: `scripts/versao-provider.sh google`.

## Provider

```hcl
# environments/prod/providers.tf
provider "google" {
  project = var.project_id
  region  = var.region
  zone    = var.zone
}
```

O provider `google-beta` existe em paralelo para recursos/campos em beta. Só declare-o se
realmente precisar de um recurso beta — e nesse caso o recurso precisa apontar
`provider = google-beta` explicitamente.

## Autenticação

Nunca chave de service account em JSON dentro do repositório. Em ordem de preferência:

1. **Workload Identity Federation** no CI — sem chave de longa duração.
2. **Service account anexada** à VM/runner.
3. **`gcloud auth application-default login`** local.

Se precisar impersonar: `impersonate_service_account = var.deploy_sa_email` no provider.

## Nomes e labels

Nome de recurso no GCP costuma exigir minúsculas, dígitos e hífen, começando por letra.
Bucket é global; sufixe com o projeto.

```hcl
locals {
  name = "${var.project}-${var.environment}" # kube-news-prod

  labels = {
    project     = var.project
    environment = var.environment
    managed_by  = "terraform"
  }
}
```

GCP usa `labels` (não `tags` — `tags` no GCE é lista de strings para regras de firewall, coisa
diferente). Passe o mapa de labels via variável do módulo.

## Recursos frequentes

| Necessidade | Recursos principais |
|---|---|
| Rede | `google_compute_network`, `google_compute_subnetwork`, `google_compute_firewall`, `google_compute_router`, `google_compute_router_nat` |
| Banco | `google_sql_database_instance`, `google_sql_database`, `google_sql_user` |
| Container | `google_artifact_registry_repository`, `google_cloud_run_v2_service` |
| Kubernetes | `google_container_cluster`, `google_container_node_pool` |
| Segredo | `google_secret_manager_secret`, `google_secret_manager_secret_version` |
| IAM | `google_service_account`, `google_project_iam_member` |
| Storage | `google_storage_bucket` |

## Pegadinhas

- **IAM: `_member` vs `_binding` vs `_policy`.** `google_project_iam_member` é aditivo e
  seguro. `_binding` sobrescreve todos os membros daquele papel; `_policy` sobrescreve a
  política inteira do projeto — os dois últimos derrubam acessos que você não criou. Use
  `_member` por padrão.
- **`deletion_protection`** vem `true` por default em `google_sql_database_instance` e
  `google_container_cluster`. Em dev, desligue explicitamente; em prod, deixe ligado.
- **Cluster GKE com node pool default**: use `remove_default_node_pool = true` +
  `initial_node_count = 1` e declare os pools como `google_container_node_pool` separados,
  senão qualquer mudança de pool recria o cluster.
- **APIs desabilitadas**: `apply` falha com "API not enabled". Habilite via
  `google_project_service` (com `disable_on_destroy = false`) antes dos recursos que dependem
  dela.
