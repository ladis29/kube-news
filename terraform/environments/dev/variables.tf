variable "project" {
  type        = string
  description = "Nome do projeto, usado em nomes e tags."
  default     = "kube-news"
}

variable "environment" {
  type        = string
  description = "Nome do ambiente."

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment deve ser dev, staging ou prod."
  }
}

variable "region" {
  type        = string
  description = "Região AWS deste ambiente."
}

variable "owner" {
  type        = string
  description = "Responsável pelos recursos, para tag de cobrança e contato."
}

# --- Rede ---------------------------------------------------------------------

variable "vpc_cidr" {
  type        = string
  description = "CIDR da VPC nova."
}

variable "azs" {
  type        = list(string)
  description = "AZs usadas pelo cluster."
}

variable "single_nat_gateway" {
  type        = bool
  description = "Um único NAT Gateway para toda a VPC (economia em dev)."
  default     = false
}

# --- Cluster ------------------------------------------------------------------

variable "kubernetes_version" {
  type        = string
  description = "Versão minor do Kubernetes."
}

variable "endpoint_public_access" {
  type        = bool
  description = "Expõe o endpoint da API à internet, para kubectl fora da VPC."
  default     = false
}

variable "public_access_cidrs" {
  type        = list(string)
  description = "CIDRs autorizados no endpoint público. Vem de local.auto.tfvars ou TF_VAR_public_access_cidrs."
  # Sem default de propósito: esquecer de definir falha o plan, em vez de abrir
  # o endpoint para 0.0.0.0/0 silenciosamente.
}

variable "node_instance_types" {
  type        = list(string)
  description = "Tipos de instância dos worker nodes."
}

variable "node_desired_size" {
  type        = number
  description = "Worker nodes desejados."
}

variable "node_min_size" {
  type        = number
  description = "Mínimo de worker nodes."
}

variable "node_max_size" {
  type        = number
  description = "Máximo de worker nodes."
}
