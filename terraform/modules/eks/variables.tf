variable "nome" {
  type        = string
  description = "Prefixo dos recursos, no padrão <projeto>-<ambiente>."
}

variable "cluster_name" {
  type        = string
  description = "Nome do cluster EKS."
}

variable "kubernetes_version" {
  type        = string
  description = "Versão do Kubernetes do control plane. Confira o suporte com: aws eks describe-cluster-versions."
}

variable "subnet_ids_privadas" {
  type        = list(string)
  description = "Subnets privadas onde o control plane cria suas ENIs e onde ficam os nodes."
}

variable "subnet_ids_publicas" {
  type        = list(string)
  description = "Subnets públicas, usadas pelo cloud provider para criar o NLB internet-facing."
}

variable "public_access_cidrs" {
  type        = list(string)
  description = "CIDRs autorizados no endpoint público da API. Sem default de propósito: esquecer deve falhar o plan em vez de abrir para 0.0.0.0/0."

  validation {
    condition     = length(var.public_access_cidrs) > 0
    error_message = "Informe ao menos um CIDR. Descubra o seu com: curl -s https://checkip.amazonaws.com"
  }

  validation {
    condition     = !contains(var.public_access_cidrs, "0.0.0.0/0")
    error_message = "0.0.0.0/0 expõe a API do cluster para a internet inteira. Use o seu IP com /32."
  }
}

variable "cluster_log_types" {
  type        = list(string)
  description = "Tipos de log do control plane enviados ao CloudWatch (api, audit, authenticator, controllerManager, scheduler). Lista vazia desliga — cada tipo é cobrado por volume ingerido."
  default     = []
}

variable "tags" {
  type        = map(string)
  description = "Tags aplicadas aos recursos."
  default     = {}
}
