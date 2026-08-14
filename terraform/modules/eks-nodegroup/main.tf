# Pool de nodes gerenciado pelo EKS. Módulo separado do cluster: dá para trocar tipo de
# instância, recriar ou adicionar um segundo pool sem tocar no control plane.

data "aws_iam_policy_document" "assume_ec2" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "node" {
  name               = "${var.nome}-node"
  assume_role_policy = data.aws_iam_policy_document.assume_ec2.json

  tags = var.tags
}

# As três são obrigatórias e cada uma resolve uma coisa: registrar o node no cluster,
# dar rede aos pods (VPC CNI) e permitir puxar imagem do ECR. Faltando a última, o pod
# fica em ErrImagePull mesmo com a imagem publicada — ver Problema 6 do runbook.
resource "aws_iam_role_policy_attachment" "node" {
  for_each = toset([
    "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy",
    "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy",
    "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly",
  ])

  role       = aws_iam_role.node.name
  policy_arn = each.value
}

resource "aws_eks_node_group" "principal" {
  cluster_name    = var.cluster_name
  node_group_name = var.nodegroup_name
  node_role_arn   = aws_iam_role.node.arn
  # Nodes em subnet privada: saem para a internet pela NAT, não recebem conexão de fora.
  subnet_ids = var.subnet_ids

  instance_types = var.instance_types
  ami_type       = var.ami_type
  disk_size      = var.disk_size

  scaling_config {
    desired_size = var.desired_size
    min_size     = var.min_size
    max_size     = var.max_size
  }

  update_config {
    max_unavailable = 1
  }

  tags = var.tags

  lifecycle {
    # Se um autoscaler mexer no tamanho do pool, o Terraform não deve desfazer no
    # próximo apply. O valor da variável só vale na criação.
    ignore_changes = [scaling_config[0].desired_size]
  }

  depends_on = [aws_iam_role_policy_attachment.node]
}
