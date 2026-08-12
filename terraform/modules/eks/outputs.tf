output "cluster_name" {
  value       = aws_eks_cluster.this.name
  description = "Nome do cluster, para `aws eks update-kubeconfig`."
}

output "cluster_endpoint" {
  value       = aws_eks_cluster.this.endpoint
  description = "Endpoint da API do Kubernetes."
}

output "cluster_version" {
  value       = aws_eks_cluster.this.version
  description = "Versão minor do Kubernetes em execução."
}

output "cluster_security_group_id" {
  value       = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
  description = "SG gerenciado pelo EKS, aplicado ao control plane e aos nodes."
}

output "cluster_certificate_authority_data" {
  value       = aws_eks_cluster.this.certificate_authority[0].data
  description = "CA do cluster, em base64, para montar um kubeconfig."
}

output "oidc_issuer_url" {
  value       = aws_eks_cluster.this.identity[0].oidc[0].issuer
  description = "Issuer OIDC do cluster, base para IRSA (IAM Roles for Service Accounts)."
}

output "node_role_arn" {
  value       = aws_iam_role.node.arn
  description = "Role IAM dos worker nodes."
}
