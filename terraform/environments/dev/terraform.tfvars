environment = "dev"
region      = "us-east-1"
owner       = "ladis"

# Rede
vpc_cidr           = "10.10.0.0/16"
azs                = ["us-east-1a", "us-east-1b"]
single_nat_gateway = true # dev: um NAT só, ~US$32/mês em vez de dois

# Cluster
kubernetes_version     = "1.36" # última versão suportada pelo EKS (default desde jun/2026)
endpoint_public_access = true
# public_access_cidrs NÃO fica aqui: é o IP de quem opera, não configuração do
# ambiente. Defina em local.auto.tfvars (não versionado) ou em TF_VAR_public_access_cidrs.
# Veja local.auto.tfvars.example.

# Worker nodes
node_instance_types = ["t3.medium"]
node_desired_size   = 2
node_min_size       = 2
node_max_size       = 3 # folga de 1 para o EKS fazer rolling update sem derrubar capacidade
