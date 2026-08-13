variable "repository_name" {
  type        = string
  description = "Nome do repositório ECR. É o que aparece na imagem referenciada pelo manifesto Kubernetes."
}

variable "max_image_count" {
  type        = number
  description = "Quantas imagens mais recentes manter; as demais são expiradas pela lifecycle policy."
  default     = 10

  validation {
    condition     = var.max_image_count >= 1
    error_message = "max_image_count deve ser no mínimo 1."
  }
}

variable "tags" {
  type        = map(string)
  description = "Tags aplicadas a todos os recursos do módulo."
  default     = {}
}
