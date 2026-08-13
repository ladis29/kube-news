resource "aws_ecr_repository" "this" {
  name = var.repository_name

  # IMMUTABLE: uma tag publicada nunca muda de conteúdo. É o que torna o rollback
  # confiável — voltar para v01 devolve exatamente o bit que rodou antes. O preço é
  # que todo build novo exige tag nova; é um preço barato.
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true # varredura básica de CVE, sem custo adicional
  }

  encryption_configuration {
    encryption_type = "AES256" # chave gerenciada pelo ECR; KMS só se houver requisito
  }

  tags = merge(var.tags, { Name = var.repository_name })
}

# Sem isto o repositório cresce indefinidamente: cada build vira uma tag nova
# (consequência direta da imutabilidade) e imagem parada continua sendo cobrada.
resource "aws_ecr_lifecycle_policy" "this" {
  repository = aws_ecr_repository.this.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Mantém as ${var.max_image_count} imagens mais recentes."
        selection = {
          tagStatus   = "any"
          countType   = "imageCountMoreThan"
          countNumber = var.max_image_count
        }
        action = {
          type = "expire"
        }
      }
    ]
  })
}
