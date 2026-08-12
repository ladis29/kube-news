---
name: terraform
description: Escreve e revisa Terraform seguindo as convenções deste projeto — tudo em módulos próprios e reutilizáveis, ambientes separados por pasta (nunca workspaces), zero módulos de comunidade, e providers sempre na última versão consultada no registry. Use ao criar, editar ou revisar qualquer arquivo .tf/.tfvars, ao provisionar infraestrutura (VPC, cluster, bucket, banco, DNS, rede), ao adicionar um novo ambiente ou módulo, ao migrar de workspaces para pastas, ou ao pedir revisão de código de infraestrutura — mesmo que o pedido não cite "Terraform" por nome.
---

# Terraform

Terraform bom não é o que aplica: é o que a próxima pessoa consegue ler, reaproveitar e
mudar sem medo. Estas convenções existem para que o mesmo código sirva a dev e a prod, e
para que um `apply` em prod nunca seja uma surpresa.

Quatro regras valem em todo arquivo `.tf` deste projeto. Elas não são preferência estética —
cada uma resolve um jeito específico de a infraestrutura dar errado. Entenda o porquê e você
saberá aplicá-las em casos que este documento não previu.

## 1. Investigue antes de escrever

Nunca crie um `.tf` sem responder isto lendo o repositório:

- **Já existe Terraform aqui?** `find . -name '*.tf' -not -path '*/.terraform/*'`. Se existe,
  o trabalho é **evoluir** a estrutura que está lá, não impor uma nova por cima.
- **Qual cloud/provider?** Descubra pelo que o projeto já usa (arquivos existentes, CI,
  `docker-compose.yml`, README). Se não houver sinal nenhum, pergunte — provisionar na cloud
  errada é caro de desfazer.
- **Quais ambientes existem?** dev/staging/prod não são universais. Use os nomes que o
  projeto já usa.
- **Onde mora o state?** Backend remoto já configurado? Bucket/conta que já existe? State em
  local errado é o tipo de coisa que só dói depois.
- **O que a aplicação realmente precisa?** Leia o código: portas, variáveis de ambiente,
  serviços de dependência (banco, cache, fila). Infra que não bate com a aplicação não serve.

## 2. Tudo em módulos

Recurso escrito direto no diretório do ambiente é recurso que não se reaproveita — quando
prod precisar do mesmo, alguém copia e cola, e a partir daí os dois divergem em silêncio.

- Todo conjunto de recursos com uma responsabilidade clara vira um módulo em `modules/<nome>/`.
- O diretório do ambiente é **só composição**: blocos `module`, o `provider`, o `backend` e
  os valores em `.tfvars`. Se você está escrevendo `resource` dentro de `environments/`, quase
  sempre é sinal de que falta um módulo.
- Regra prática: **se um recurso aparece em dois ambientes, ele é um módulo por definição.**
- Módulo bom tem interface pequena e estável — poucas `variable` bem nomeadas, `output` com
  o que outros módulos precisam consumir. Módulo que expõe cinquenta variáveis para "ser
  flexível" só empurrou a complexidade para quem o chama.
- Módulo **não** contém `provider`, `backend`, nem `terraform.tfvars`. Isso é do ambiente.
  Módulo que fixa seu próprio provider não pode ser usado em duas regiões/contas.

Detalhes de anatomia, versionamento e um exemplo completo: `references/modulos.md`.

## 3. Ambientes em pastas, nunca workspaces

```
environments/
├── dev/
├── staging/
└── prod/
```

Cada pasta tem seu `backend`, seu `.tfvars` e seu state, isolados.

**Por que não `terraform workspace`:** workspaces compartilham o mesmo backend e a mesma
configuração — a diferença entre dev e prod vira `terraform.workspace == "prod" ? ... : ...`
espalhado pelo código, invisível até o `apply`. Trocar de workspace é um comando esquecível, e
esquecer significa aplicar em prod achando que era dev. Com pastas, o `cd` deixa o blast
radius explícito, prod pode divergir de dev (instância maior, multi-AZ, backup) sem
condicional nenhum, e dá para conceder permissão de CI por diretório.

Se encontrar `terraform.workspace` no código, trate como dívida a migrar (o roteiro de
migração está em `references/estrutura.md`), não como padrão a seguir.

## 4. Zero módulos de comunidade

O `source` de um `module` só pode ser:

- caminho relativo dentro do repo — `source = "../../modules/vpc"`
- repositório próprio da organização, com tag fixa — `source = "git::ssh://git@..//vpc?ref=v1.4.0"`

Nunca `terraform-aws-modules/vpc/aws`, nunca `Azure/naming/azurerm`, nunca GitHub de
terceiros. Módulo de comunidade é código de terceiro rodando com credencial de admin da sua
cloud, que muda de comportamento quando você faz `init`, e que resolve o caso geral com
dezenas de recursos que você não pediu e não entende — quando quebra, você está debugando o
módulo de outra pessoa às 3h da manhã.

Quando o usuário pedir um módulo público, não recuse e pare: **escreva o equivalente
próprio**. Abra o módulo público como *documentação* — ele diz quais recursos são
necessários — e implemente só os que este projeto precisa com os `resource` do provider. Na
prática o resultado costuma ser bem menor que o original. Diga ao usuário o que você fez e
por quê, em uma frase, sem sermão.

## 5. Provider sempre na última versão

Versão de provider escrita de memória é chute: seu conhecimento tem data de corte e o
registry não. **Consulte antes de escrever `required_providers`:**

```bash
bash .claude/skills/terraform/scripts/versao-provider.sh aws kubernetes helm
```

O script consulta o registry da HashiCorp e já imprime o bloco pronto para colar. Se não
houver rede, use WebSearch/WebFetch em `registry.terraform.io/providers/<ns>/<nome>/latest` —
mas nunca invente a versão.

Pinamos com `~>` na minor mais recente, mais o lockfile commitado:

```hcl
terraform {
  required_version = ">= 1.9"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.58"
    }
  }
}
```

`~>` deixa entrar patch (correção de bug e de segurança) e barra minor/major, que é onde mora
a mudança de comportamento. O `.terraform.lock.hcl` **é versionado** — ele é quem garante que
CI e máquina local resolvem exatamente a mesma build. Gere-o para as plataformas que o time
usa, senão o CI quebra com erro de checksum:

```bash
terraform providers lock -platform=linux_amd64 -platform=darwin_arm64
```

## 6. Convenções de código

- Arquivos por papel: `main.tf` (recursos), `variables.tf`, `outputs.tf`, `versions.tf`
  (bloco `terraform`), `providers.tf` e `backend.tf` nos ambientes.
- Toda `variable` com `type` e `description`. `default` só quando existe um padrão realmente
  seguro — variável obrigatória sem default falha cedo, que é melhor que aplicar errado.
- `validation` onde o domínio é fechado (nome de ambiente, tamanho de instância, CIDR).
- `sensitive = true` em senha, token e chave. Segredo **nunca** entra em `.tf` nem em
  `.tfvars` versionado — vem de variável de ambiente `TF_VAR_*` ou de um secret manager.
- Nomes em `snake_case`, singular, sem repetir o tipo: `aws_s3_bucket.assets`, não
  `aws_s3_bucket.assets_bucket`.
- Tags/labels padrão em tudo que aceita (`environment`, `project`, `managed_by = "terraform"`)
  — é o que permite achar e cobrar o recurso depois.
- `count`/`for_each` para repetição real, não para simular ambiente. Prefira `for_each` quando
  os itens têm identidade: com `count`, remover o item do meio da lista recria todos os
  seguintes.

## 7. Valide antes de entregar

Código de infra que nunca passou por `validate` não está pronto. Rode:

```bash
bash .claude/skills/terraform/scripts/validar.sh <diretorio-raiz-do-terraform>
```

Ele formata-checa, roda `init -backend=false` + `validate` em cada módulo e ambiente, e ainda
varre o código atrás de violação das regras 3 e 4 (workspaces e módulo de comunidade). Mostre
a saída ao usuário.

Se houver credencial configurada, ofereça `terraform plan` — é o que revela o que o
`validate` não vê. **Nunca rode `apply` sem confirmação explícita do usuário**: `apply` cria
recurso que custa dinheiro e pode destruir o que já existe.

## Qual reference ler

Leia **apenas** o que a tarefa pede — é o que mantém o contexto enxuto.

| Situação | Leia |
|---|---|
| Estruturar projeto novo, adicionar ambiente, backend/state, migrar de workspace | `references/estrutura.md` |
| Criar/refatorar módulo, ou substituir um módulo de comunidade | `references/modulos.md` |
| Recursos e autenticação AWS | `references/aws.md` |
| Recursos e autenticação Azure | `references/azurerm.md` |
| Recursos e autenticação GCP | `references/google.md` |
| Providers `kubernetes` e `helm` | `references/kubernetes.md` |
