output "nodegroup_name" {
  description = "Nome do node group criado."
  value       = aws_eks_node_group.principal.node_group_name
}

output "node_role_arn" {
  description = "ARN da role das instâncias, para conceder permissões adicionais aos pods via node."
  value       = aws_iam_role.node.arn
}
