# Rede do cluster: VPC, subnets públicas e privadas por AZ, IGW e uma única NAT.
#
# NAT única e não uma por AZ: é o maior custo fixo do ambiente (~US$32/mês). Uma só
# significa que a queda daquela AZ tira a saída de internet dos nodes das outras — trade-off
# aceito em dev, e o motivo de este valor ser variável em vez de constante.

locals {
  # Subnets derivadas do CIDR da VPC: /16 vira /20s. As públicas ocupam os primeiros
  # blocos, as privadas começam no índice 8 — deixa espaço para crescer sem renumerar.
  subnets_publicas = [for i, az in var.azs : cidrsubnet(var.vpc_cidr, 4, i)]
  subnets_privadas = [for i, az in var.azs : cidrsubnet(var.vpc_cidr, 4, i + 8)]
}

resource "aws_vpc" "principal" {
  cidr_block = var.vpc_cidr

  # Os dois são exigidos pelo EKS: sem resolução de DNS, os nodes não registram no cluster.
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(var.tags, { Name = var.nome })
}

resource "aws_internet_gateway" "principal" {
  vpc_id = aws_vpc.principal.id

  tags = merge(var.tags, { Name = var.nome })
}

resource "aws_subnet" "publica" {
  for_each = { for i, az in var.azs : az => i }

  vpc_id                  = aws_vpc.principal.id
  availability_zone       = each.key
  cidr_block              = local.subnets_publicas[each.value]
  map_public_ip_on_launch = true

  tags = merge(var.tags, {
    Name = "${var.nome}-publica-${each.key}"
    # Sem estas duas tags o cloud provider do EKS não encontra a subnet e o Service
    # type: LoadBalancer fica pendente para sempre, sem mensagem de erro útil.
    "kubernetes.io/role/elb"                    = "1"
    "kubernetes.io/cluster/${var.cluster_name}" = "shared"
  })
}

resource "aws_subnet" "privada" {
  for_each = { for i, az in var.azs : az => i }

  vpc_id            = aws_vpc.principal.id
  availability_zone = each.key
  cidr_block        = local.subnets_privadas[each.value]

  tags = merge(var.tags, {
    Name                                        = "${var.nome}-privada-${each.key}"
    "kubernetes.io/role/internal-elb"           = "1"
    "kubernetes.io/cluster/${var.cluster_name}" = "shared"
  })
}

resource "aws_eip" "nat" {
  domain = "vpc"

  tags = merge(var.tags, { Name = "${var.nome}-nat" })
}

resource "aws_nat_gateway" "principal" {
  allocation_id = aws_eip.nat.id
  # A NAT mora numa subnet pública — é de lá que ela alcança o IGW.
  subnet_id = aws_subnet.publica[var.azs[0]].id

  tags = merge(var.tags, { Name = var.nome })

  depends_on = [aws_internet_gateway.principal]
}

resource "aws_route_table" "publica" {
  vpc_id = aws_vpc.principal.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.principal.id
  }

  tags = merge(var.tags, { Name = "${var.nome}-publica" })
}

# Uma tabela só para as privadas, porque a NAT também é uma só. Com NAT por AZ,
# aqui passariam a existir N tabelas, uma por zona.
resource "aws_route_table" "privada" {
  vpc_id = aws_vpc.principal.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.principal.id
  }

  tags = merge(var.tags, { Name = "${var.nome}-privada" })
}

resource "aws_route_table_association" "publica" {
  for_each = aws_subnet.publica

  subnet_id      = each.value.id
  route_table_id = aws_route_table.publica.id
}

resource "aws_route_table_association" "privada" {
  for_each = aws_subnet.privada

  subnet_id      = each.value.id
  route_table_id = aws_route_table.privada.id
}
