output "cluster_name" {
  description = "Nome do cluster."
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "Endpoint da API do cluster."
  value       = module.eks.cluster_endpoint
}

output "kubeconfig_comando" {
  description = "Comando que registra o cluster no kubeconfig (passo 2.1 do runbook)."
  value       = "aws eks update-kubeconfig --name ${module.eks.cluster_name} --region ${var.region} --alias ${module.eks.cluster_name}"
}

output "vpc_id" {
  description = "ID da VPC criada."
  value       = module.rede.vpc_id
}
