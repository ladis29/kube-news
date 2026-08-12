output "vpc_id" {
  value       = aws_vpc.this.id
  description = "ID da VPC criada."
}

output "vpc_cidr_block" {
  value       = aws_vpc.this.cidr_block
  description = "CIDR da VPC."
}

output "private_subnet_ids" {
  value       = [for s in aws_subnet.private : s.id]
  description = "Subnets privadas — onde os worker nodes rodam."
}

output "public_subnet_ids" {
  value       = [for s in aws_subnet.public : s.id]
  description = "Subnets públicas — hospedam apenas NAT Gateway e load balancers internet-facing."
}

output "nat_public_ips" {
  value       = [for e in aws_eip.nat : e.public_ip]
  description = "IPs de saída da VPC, para liberar em allowlists de terceiros."
}
