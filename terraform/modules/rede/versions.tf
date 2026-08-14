# Só required_providers: o provider configurado (região, credencial) é do ambiente.
# Módulo que fixa o próprio provider não pode ser usado em duas regiões ou contas.
terraform {
  required_version = ">= 1.9"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.60"
    }
  }
}
