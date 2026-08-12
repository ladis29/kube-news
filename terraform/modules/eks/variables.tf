variable "cluster_name" {
  type        = string
  description = "Nome do cluster EKS."
}

variable "kubernetes_version" {
  type        = string
  description = "Versão minor do Kubernetes (ex.: 1.36). O EKS gerencia o patch."

  validation {
    condition     = can(regex("^1\\.[0-9]+$", var.kubernetes_version))
    error_message = "kubernetes_version deve ser uma minor no formato 1.NN (ex.: 1.36), sem patch."
  }
}

variable "subnet_ids" {
  type        = list(string)
  description = "Subnets privadas onde o control plane cria ENIs e os worker nodes rodam."
}

variable "endpoint_public_access" {
  type        = bool
  description = "Expõe o endpoint da API do cluster à internet (protegido por IAM/RBAC). O acesso privado fica sempre ligado."
  default     = false
}

variable "public_access_cidrs" {
  type        = list(string)
  description = "CIDRs autorizados a alcançar o endpoint público. Restrinja ao IP do escritório/VPN quando possível."
  default     = ["0.0.0.0/0"]
}

variable "node_instance_types" {
  type        = list(string)
  description = "Tipos de instância dos worker nodes. Vários tipos aumentam a chance de capacidade disponível."
}

variable "node_desired_size" {
  type        = number
  description = "Quantidade de worker nodes desejada."
}

variable "node_min_size" {
  type        = number
  description = "Mínimo de worker nodes."
}

variable "node_max_size" {
  type        = number
  description = "Máximo de worker nodes. Precisa ser maior que o desired para o EKS conseguir fazer rolling update sem downtime."
}

variable "node_disk_size" {
  type        = number
  description = "Tamanho do disco EBS de cada node, em GB."
  default     = 20
}

variable "enabled_cluster_log_types" {
  type        = list(string)
  description = "Logs do control plane enviados ao CloudWatch. Lista vazia desliga (cada tipo gera custo de ingestão)."
  default     = []
}

variable "tags" {
  type        = map(string)
  description = "Tags aplicadas aos recursos do módulo."
  default     = {}
}
