variable "project" {
  type        = string
  description = "Nome do projeto, usado como prefixo dos recursos."
  default     = "kube-news"
}

variable "environment" {
  type        = string
  description = "Nome do ambiente."
  default     = "dev"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "Ambiente precisa ser dev, staging ou prod."
  }
}

variable "region" {
  type        = string
  description = "Região AWS."
  default     = "us-east-1"
}

variable "vpc_cidr" {
  type        = string
  description = "CIDR da VPC."
  default     = "10.20.0.0/16"
}

variable "azs" {
  type        = list(string)
  description = "Zonas de disponibilidade usadas pelo cluster."
  default     = ["us-east-1a", "us-east-1b"]
}

variable "kubernetes_version" {
  type        = string
  description = "Versão do Kubernetes do control plane."
  default     = "1.36"
}

# Sem default de propósito. Esquecer de definir deve falhar o plan em vez de abrir o
# endpoint da API para a internet inteira. Defina em local.auto.tfvars (não versionado)
# ou em TF_VAR_public_access_cidrs. Ver Problema 12 do runbook.
variable "public_access_cidrs" {
  type        = list(string)
  description = "CIDRs autorizados no endpoint público da API do cluster. Descubra o seu com: curl -s https://checkip.amazonaws.com"
}

variable "node_instance_types" {
  type        = list(string)
  description = "Tipos de instância dos nodes."
  default     = ["t3.medium"]
}

variable "node_desired_size" {
  type        = number
  description = "Quantidade inicial de nodes."
  default     = 2
}

variable "node_min_size" {
  type        = number
  description = "Mínimo de nodes."
  default     = 1
}

variable "node_max_size" {
  type        = number
  description = "Máximo de nodes."
  default     = 3
}
