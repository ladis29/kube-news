output "cluster_name" {
  value       = module.eks.cluster_name
  description = "Nome do cluster EKS."
}

output "cluster_endpoint" {
  value       = module.eks.cluster_endpoint
  description = "Endpoint da API do Kubernetes."
}

output "cluster_version" {
  value       = module.eks.cluster_version
  description = "Versão do Kubernetes em execução."
}

output "oidc_issuer_url" {
  value       = module.eks.oidc_issuer_url
  description = "Issuer OIDC, base para IRSA."
}

output "vpc_id" {
  value       = module.network.vpc_id
  description = "ID da VPC criada."
}

output "private_subnet_ids" {
  value       = module.network.private_subnet_ids
  description = "Subnets privadas dos worker nodes."
}

output "ecr_repository_url" {
  value       = module.ecr.repository_url
  description = "Repositório de imagens da aplicação; usado no docker tag/push."
}

output "kubeconfig_command" {
  value       = "aws eks update-kubeconfig --name ${module.eks.cluster_name} --region ${var.region}"
  description = "Comando para configurar o kubectl neste cluster."
}
