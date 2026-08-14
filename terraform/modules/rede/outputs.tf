output "vpc_id" {
  description = "ID da VPC."
  value       = aws_vpc.principal.id
}

output "subnet_ids_publicas" {
  description = "IDs das subnets públicas (onde o NLB internet-facing é criado)."
  value       = [for s in aws_subnet.publica : s.id]
}

output "subnet_ids_privadas" {
  description = "IDs das subnets privadas (onde ficam os nodes)."
  value       = [for s in aws_subnet.privada : s.id]
}
