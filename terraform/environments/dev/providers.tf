# Provider configurado só aqui, no ambiente — nunca dentro de um módulo.
# Credencial vem do ambiente (AWS_PROFILE / role), nunca de access_key no .tf.
provider "aws" {
  region = var.region

  # Aplica as tags a tudo que o provider criar, sem repetir `tags =` recurso a recurso.
  default_tags {
    tags = local.tags
  }
}
