variable "name" {
  type        = string
  description = "Prefixo de nome dos recursos de rede (ex.: kube-news-dev)."
}

variable "cidr_block" {
  type        = string
  description = "CIDR da VPC. Precisa comportar as subnets públicas e privadas."

  validation {
    condition     = can(cidrhost(var.cidr_block, 0))
    error_message = "cidr_block deve ser um CIDR IPv4 válido (ex.: 10.10.0.0/16)."
  }
}

variable "azs" {
  type        = list(string)
  description = "Availability Zones onde criar um par de subnets (uma pública, uma privada) cada."

  validation {
    condition     = length(var.azs) >= 2
    error_message = "O EKS exige subnets em pelo menos duas AZs."
  }
}

variable "single_nat_gateway" {
  type        = bool
  description = "Usa um único NAT Gateway para todas as AZs. Barato em dev; em prod use um por AZ para não ter AZ dependente de outra."
  default     = false
}

variable "tags" {
  type        = map(string)
  description = "Tags aplicadas aos recursos do módulo."
  default     = {}
}
