# State deste ambiente. Cada ambiente tem uma `key` própria — nunca compartilhe.
#
# O bucket precisa existir ANTES do primeiro `terraform init`: é o ovo e a galinha do
# backend remoto, e por isso ele é criado fora deste código (bootstrap por CLI):
#
#   aws s3api create-bucket --bucket kube-news-tfstate-992382606185 --region us-east-1
#   aws s3api put-bucket-versioning --bucket kube-news-tfstate-992382606185 \
#     --versioning-configuration Status=Enabled
#   aws s3api put-bucket-encryption --bucket kube-news-tfstate-992382606185 \
#     --server-side-encryption-configuration \
#     '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
#   aws s3api put-public-access-block --bucket kube-news-tfstate-992382606185 \
#     --public-access-block-configuration \
#     'BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true'
#
# Versionamento não é luxo: o state guarda o mapa inteiro da infra e não se edita à mão —
# quando algo corromper, a versão anterior é o caminho de volta.
terraform {
  backend "s3" {
    bucket = "tf-agentic-lock"
    key    = "kube-news/dev/terraform.tfstate"
    region = "us-east-1"

    encrypt = true
    # Lock nativo do S3 (objeto .tflock ao lado do state). Dispensa a tabela DynamoDB
    # que o backend exigia antes — um recurso a menos para criar e pagar.
    use_lockfile = true
  }
}
