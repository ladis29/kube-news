output "cluster_name" {
  description = "Nome do cluster, para o aws eks update-kubeconfig."
  value       = aws_eks_cluster.principal.name
}

output "cluster_endpoint" {
  description = "Endpoint da API do cluster."
  value       = aws_eks_cluster.principal.endpoint
}

output "cluster_version" {
  description = "Versão do Kubernetes em execução."
  value       = aws_eks_cluster.principal.version
}

output "cluster_security_group_id" {
  description = "Security group gerenciado pelo EKS, usado na comunicação control plane <-> nodes."
  value       = aws_eks_cluster.principal.vpc_config[0].cluster_security_group_id
}
