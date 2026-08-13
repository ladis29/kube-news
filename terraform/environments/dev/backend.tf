terraform {
  backend "s3" {
    bucket       = "tf-agentic-lock"
    key          = "kube-news/dev/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true # lock nativo do S3; dispensa tabela DynamoDB
  }
}
