output "repository_url" {
  value       = aws_ecr_repository.this.repository_url
  description = "URL do repositório, usada no docker tag/push e na imagem do Deployment."
}

output "repository_arn" {
  value       = aws_ecr_repository.this.arn
  description = "ARN do repositório, base para políticas de acesso."
}

output "repository_name" {
  value       = aws_ecr_repository.this.name
  description = "Nome do repositório."
}
