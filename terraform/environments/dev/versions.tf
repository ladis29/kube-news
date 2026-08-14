# Versões consultadas no registry em 2026-08-13 (aws 6.60.0).
# `~>` deixa entrar patch (correção de bug e segurança) e barra minor/major, que é onde
# mora a mudança de comportamento. O .terraform.lock.hcl é versionado junto.
terraform {
  required_version = ">= 1.9"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.60"
    }
  }
}
