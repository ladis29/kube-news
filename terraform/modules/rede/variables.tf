variable "nome" {
  type        = string
  description = "Prefixo dos recursos, no padrão <projeto>-<ambiente> (ex.: kube-news-dev)."
}

variable "cluster_name" {
  type        = string
  description = "Nome do cluster EKS que usará esta rede. Vira tag nas subnets — é por ela que o cloud provider do EKS descobre onde criar o balanceador."
}

variable "vpc_cidr" {
  type        = string
  description = "CIDR da VPC."

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr precisa ser um CIDR IPv4 válido (ex.: 10.20.0.0/16)."
  }
}

variable "azs" {
  type        = list(string)
  description = "Zonas de disponibilidade. O EKS exige no mínimo duas."

  validation {
    condition     = length(var.azs) >= 2
    error_message = "O EKS exige subnets em pelo menos duas AZs."
  }
}

variable "tags" {
  type        = map(string)
  description = "Tags aplicadas aos recursos."
  default     = {}
}
