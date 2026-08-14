# Ambiente dev. Aqui só existe composição: nenhum `resource`, só blocos `module`.
# Se algum dia for preciso escrever um resource neste arquivo, é sinal de que falta módulo.

locals {
  nome         = "${var.project}-${var.environment}"
  cluster_name = "${var.project}-${var.environment}"

  tags = {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

module "rede" {
  source = "../../modules/rede"

  nome         = local.nome
  cluster_name = local.cluster_name
  vpc_cidr     = var.vpc_cidr
  azs          = var.azs
  tags         = local.tags
}

module "eks" {
  source = "../../modules/eks"

  nome                = local.nome
  cluster_name        = local.cluster_name
  kubernetes_version  = var.kubernetes_version
  subnet_ids_privadas = module.rede.subnet_ids_privadas
  subnet_ids_publicas = module.rede.subnet_ids_publicas
  public_access_cidrs = var.public_access_cidrs
  tags                = local.tags
}

module "nodegroup" {
  source = "../../modules/eks-nodegroup"

  nome           = local.nome
  cluster_name   = module.eks.cluster_name
  nodegroup_name = "${local.nome}-default"
  subnet_ids     = module.rede.subnet_ids_privadas

  instance_types = var.node_instance_types
  desired_size   = var.node_desired_size
  min_size       = var.node_min_size
  max_size       = var.node_max_size

  tags = local.tags
}

# O repositório ECR NÃO é gerenciado aqui, de propósito: ele guarda as imagens e precisa
# sobreviver a um terraform destroy do cluster. É criado por CLI (passo 2.3 do runbook) e
# apagado na etapa 4 do scripts/destruir-tudo.sh.
