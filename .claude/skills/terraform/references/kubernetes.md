# Kubernetes e Helm

Confirme as versões atuais antes de escrever: `scripts/versao-provider.sh kubernetes helm`.

## Antes de tudo: isto pertence ao Terraform?

Terraform é bom em provisionar o **cluster** e o que tem ciclo de vida de infraestrutura
(namespaces, RBAC, storage class, ingress controller, secrets vindos do cloud provider).
Deployment de aplicação — o que muda a cada release — costuma pertencer ao pipeline de CD
(Argo CD, Flux, `helm upgrade`), não ao `terraform apply`. Misturar os dois faz o plano de
infraestrutura falhar por causa de um rollout de app.

Regra prática: se muda junto com o código da aplicação, não é Terraform.

## Provider kubernetes

Configurado no ambiente, apontando para o cluster que outro módulo criou:

```hcl
# environments/prod/providers.tf
provider "kubernetes" {
  host                   = module.cluster.endpoint
  cluster_ca_certificate = base64decode(module.cluster.ca_certificate)

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", module.cluster.name]
  }
}
```

Prefira `exec` (token gerado na hora) a `token` estático — token estático expira e vaza para
o state. Em máquina de desenvolvedor, `config_path = "~/.kube/config"` resolve.

**Cuidado com o problema do provider dependente**: se o provider é configurado a partir de um
output do módulo que cria o cluster, o Terraform não consegue planejar os recursos Kubernetes
enquanto o cluster não existe. Separe em dois diretórios/states — um para o cluster, outro
para o que roda dentro dele. É a solução limpa; `-target` é remendo.

## Provider helm (major 3.x)

A 3.x migrou para o Plugin Framework e **mudou a sintaxe**: `kubernetes` deixou de ser bloco e
virou objeto aninhado, e `set` virou lista de objetos em vez de blocos repetidos.

```hcl
provider "helm" {
  kubernetes = {
    host                   = module.cluster.endpoint
    cluster_ca_certificate = base64decode(module.cluster.ca_certificate)

    exec = {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", module.cluster.name]
    }
  }
}

resource "helm_release" "ingress" {
  name       = "ingress-nginx"
  repository = "https://kubernetes.github.io/ingress-nginx"
  chart      = "ingress-nginx"
  version    = "4.11.3" # sempre pinado: chart sem versão muda debaixo de você
  namespace  = kubernetes_namespace.ingress.metadata[0].name

  set = [
    {
      name  = "controller.replicaCount"
      value = 2
    },
  ]
}
```

Se encontrar código com `set { ... }` em bloco ou `kubernetes { ... }` dentro do provider, é
sintaxe da 2.x — atualize ao migrar.

Note que **chart de terceiros num `helm_release` não é "módulo de comunidade"** e não viola a
regra 4: a regra é sobre `module.source` em Terraform. Ainda assim, pine a `version` do chart
e prefira charts oficiais do projeto.

## Recursos frequentes

| Necessidade | Recursos |
|---|---|
| Namespace | `kubernetes_namespace` |
| Config e segredo | `kubernetes_config_map`, `kubernetes_secret` |
| Workload | `kubernetes_deployment`, `kubernetes_service`, `kubernetes_ingress_v1` |
| RBAC | `kubernetes_service_account`, `kubernetes_role`, `kubernetes_role_binding` |
| Escala | `kubernetes_horizontal_pod_autoscaler_v2` |
| Chart | `helm_release` |
| Manifesto arbitrário | `kubernetes_manifest` (evite quando houver recurso tipado: ele precisa do cluster acessível já no `plan`) |

## Pegadinhas

- **`metadata` é lista**: acesse com `metadata[0].name`, sempre.
- **`kubernetes_secret` fica em claro no state.** Prefira puxar do secret manager da cloud
  (External Secrets Operator, CSI driver) a materializar segredo via Terraform.
- **Recursos `_v1` vs sem sufixo**: use as versões `_v1` (ex.: `kubernetes_ingress_v1`); as
  antigas apontam para APIs já removidas do Kubernetes.
- **Prefixo de nome**: `generate_name` cria nome novo a cada apply. Use `name` fixo salvo
  quando quiser exatamente esse comportamento.
