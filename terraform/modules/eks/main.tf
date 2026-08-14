# Cluster EKS: a role do control plane e o cluster em si.
# Os nodes vivem no módulo eks-nodegroup, que tem ciclo de vida próprio (dá para trocar
# tipo de instância ou recriar o pool sem tocar no control plane).

data "aws_iam_policy_document" "assume_eks" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["eks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "cluster" {
  name               = "${var.nome}-cluster"
  assume_role_policy = data.aws_iam_policy_document.assume_eks.json

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "cluster" {
  role       = aws_iam_role.cluster.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}

resource "aws_eks_cluster" "principal" {
  name     = var.cluster_name
  version  = var.kubernetes_version
  role_arn = aws_iam_role.cluster.arn

  vpc_config {
    # O control plane cria ENIs nas subnets privadas; as públicas entram para que o
    # cloud provider consiga criar o NLB internet-facing do Service da aplicação.
    subnet_ids              = concat(var.subnet_ids_privadas, var.subnet_ids_publicas)
    endpoint_private_access = true
    endpoint_public_access  = true

    # Sem default na variável de propósito: esquecer deve falhar o plan, não abrir a
    # API do cluster para 0.0.0.0/0 em silêncio. Ver Problema 12 do runbook.
    public_access_cidrs = var.public_access_cidrs
  }

  access_config {
    # authentication_mode = "API" substitui o ConfigMap aws-auth, que é o mecanismo
    # legado. bootstrap_... dá admin a quem cria o cluster — sem isso o primeiro
    # kubectl responde "Unauthorized" e não há caminho de dentro para se autorizar.
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = true
  }

  # Logs do control plane vão para o CloudWatch e são cobrados por volume ingerido.
  # Lista vazia = desligado, que é o default deste ambiente.
  enabled_cluster_log_types = var.cluster_log_types

  tags = var.tags

  depends_on = [aws_iam_role_policy_attachment.cluster]
}

# Os addons vpc-cni, coredns e kube-proxy NÃO são declarados aqui de propósito: o EKS
# instala as versões default junto com o cluster. Declará-los como aws_eks_addon exigiria
# ordenar o coredns depois do nodegroup (sem node ele não agenda e a criação estoura o
# timeout). Fixar a versão dos addons é o próximo passo natural quando houver mais de um
# ambiente — aí vale pagar o custo dessa ordenação.
