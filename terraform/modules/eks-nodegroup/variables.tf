variable "nome" {
  type        = string
  description = "Prefixo dos recursos, no padrão <projeto>-<ambiente>."
}

variable "cluster_name" {
  type        = string
  description = "Cluster EKS ao qual este pool se registra."
}

variable "nodegroup_name" {
  type        = string
  description = "Nome do node group."
}

variable "subnet_ids" {
  type        = list(string)
  description = "Subnets onde os nodes sobem. Devem ser as privadas."
}

variable "instance_types" {
  type        = list(string)
  description = "Tipos de instância do pool."
  default     = ["t3.medium"]
}

variable "ami_type" {
  type        = string
  description = "Família de AMI do EKS. Precisa casar com a arquitetura da imagem publicada: AL2023_x86_64_STANDARD para amd64, AL2023_ARM_64_STANDARD para arm64 (ver Problema 9 do runbook)."
  default     = "AL2023_x86_64_STANDARD"

  validation {
    condition     = contains(["AL2023_x86_64_STANDARD", "AL2023_ARM_64_STANDARD"], var.ami_type)
    error_message = "Use AL2023_x86_64_STANDARD ou AL2023_ARM_64_STANDARD."
  }
}

variable "disk_size" {
  type        = number
  description = "Tamanho do disco EBS de cada node, em GB."
  default     = 20
}

variable "desired_size" {
  type        = number
  description = "Quantidade inicial de nodes. Só vale na criação: mudanças posteriores são ignoradas (ver lifecycle)."
  default     = 2
}

variable "min_size" {
  type        = number
  description = "Mínimo de nodes."
  default     = 1
}

variable "max_size" {
  type        = number
  description = "Máximo de nodes."
  default     = 3
}

variable "tags" {
  type        = map(string)
  description = "Tags aplicadas aos recursos."
  default     = {}
}
