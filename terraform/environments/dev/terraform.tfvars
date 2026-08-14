# Valores deste ambiente. Sem segredo aqui — é versionado.
# public_access_cidrs NÃO entra neste arquivo: ele varia por máquina/rede e mora em
# local.auto.tfvars (não versionado) ou em TF_VAR_public_access_cidrs.

project     = "kube-news"
environment = "dev"
region      = "us-east-1"

vpc_cidr = "10.20.0.0/16"
azs      = ["us-east-1a", "us-east-1b"]

kubernetes_version = "1.36"

node_instance_types = ["t3.medium"]
node_desired_size   = 2
node_min_size       = 1
node_max_size       = 3
