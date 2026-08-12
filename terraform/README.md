# Infraestrutura — kube-news

Cluster EKS em VPC privada, provisionado com Terraform.

```
terraform/
├── modules/
│   ├── network/   # VPC, subnets públicas e privadas, IGW, NAT, rotas
│   └── eks/       # cluster EKS, IAM do control plane e dos nodes, node group
└── environments/
    └── dev/       # composição + valores deste ambiente
```

## O que é criado (dev)

| Recurso | Configuração |
|---|---|
| VPC | `10.10.0.0/16`, DNS hostnames ligado |
| Subnets privadas | `10.10.32.0/20` e `10.10.48.0/20` (us-east-1a, us-east-1b) — onde os nodes rodam |
| Subnets públicas | `10.10.0.0/20` e `10.10.16.0/20` — só NAT Gateway e IGW |
| NAT Gateway | 1 (compartilhado entre as AZs, para baratear dev) |
| Cluster EKS | Kubernetes **1.36**, endpoint privado + público |
| Worker nodes | Managed node group, 2× `t3.medium`, disco 20 GB, min 2 / max 3 |

O control plane e os nodes vivem exclusivamente nas subnets privadas; a saída para
internet (pull de imagem, chamadas à API da AWS) passa pelo NAT Gateway.

## Uso

```bash
cd terraform/environments/dev

# Seu IP de acesso à API do cluster — arquivo local, não versionado.
cp local.auto.tfvars.example local.auto.tfvars
$EDITOR local.auto.tfvars

terraform init
terraform plan
terraform apply    # ~15 min: o control plane sozinho leva ~10

aws eks update-kubeconfig --name kube-news-dev --region us-east-1
kubectl get nodes
```

O state fica em `s3://tf-agentic-lock-992382606185-us-east-1-an/kube-news/dev/terraform.tfstate`,
com lock nativo do S3 (`use_lockfile`).

## Adicionar staging ou prod

`cp -r environments/dev environments/prod`, troque a `key` do backend e ajuste o
`terraform.tfvars` (CIDR distinto, `single_nat_gateway = false`, instâncias maiores,
`public_access_cidrs` restrito). Os módulos são os mesmos — não duplique recursos.

## Custo aproximado (dev, us-east-1)

Control plane EKS ~US$73/mês + 2× t3.medium ~US$60/mês + NAT Gateway ~US$32/mês + EIP
e tráfego. Ordem de grandeza: **US$170/mês** com o cluster ligado 24/7.
