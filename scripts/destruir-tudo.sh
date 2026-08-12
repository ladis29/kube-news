#!/usr/bin/env bash
#
# Destrói o ambiente na ordem que evita cobrança órfã.
#
# A ordem existe por um motivo concreto: o load balancer é criado pelo Kubernetes, não
# pelo Terraform, e mantém ENIs dentro das subnets que o Terraform gerencia. Rodar
# `terraform destroy` com o Service ainda de pé falha com DependencyViolation no meio
# da destruição — sobra um ambiente pela metade, com a rede presa e o balanceador
# continuando a ser cobrado.
#
# Etapas:
#   1. remove os objetos do Kubernetes  (o Service some, a AWS destrói o balanceador)
#   2. espera balanceador e ENIs sumirem de verdade
#   3. terraform destroy                (cluster, nodegroup, VPC, NAT, IAM)
#   4. apaga o repositório ECR          (criado fora do Terraform, sobrevive ao destroy)
#   5. limpa rastros locais             (kubeconfig, /etc/hosts, imagens, login docker)
#   6. verifica na conta que não sobrou nada cobrando
#
# Uso:
#   ./scripts/destruir-tudo.sh --dry-run     # mostra o plano, não executa nada
#   ./scripts/destruir-tudo.sh               # pede confirmação antes de destruir
#   ./scripts/destruir-tudo.sh --yes         # sem confirmação (CI)
#   ./scripts/destruir-tudo.sh --so-app      # só o Kubernetes: derruba o LB, mantém cluster
#   ./scripts/destruir-tudo.sh --manter-ecr  # preserva o repositório e as imagens
#
# Variáveis: REGION (us-east-1), NAMESPACE (kube-news), ECR_REPO (kube-news),
#            TF_DIR (terraform/environments/dev), MANIFESTO (k8s/kube-news.yaml)

set -euo pipefail

REGION="${REGION:-us-east-1}"
NAMESPACE="${NAMESPACE:-kube-news}"
ECR_REPO="${ECR_REPO:-kube-news}"
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TF_DIR="${TF_DIR:-$RAIZ/terraform/environments/dev}"
MANIFESTO="${MANIFESTO:-$RAIZ/k8s/kube-news.yaml}"

DRY_RUN=false; ASSUME_YES=false; SO_APP=false; MANTER_ECR=false; SO_VERIFICAR=false

for arg in "$@"; do
  case "$arg" in
    --dry-run)    DRY_RUN=true ;;
    --yes|-y)     ASSUME_YES=true ;;
    --so-app)     SO_APP=true ;;
    --manter-ecr) MANTER_ECR=true ;;
    --verificar)  SO_VERIFICAR=true ;;
    -h|--help)    sed -n '2,30p' "$0" | sed 's/^# \?//'; exit 0 ;;
    *)            echo "erro: opção desconhecida '$arg'" >&2; exit 2 ;;
  esac
done

log()   { printf '\n\033[1m%s\033[0m\n' "$*"; }
info()  { printf '    %s\n' "$*"; }
erro()  { printf 'erro: %s\n' "$*" >&2; exit 1; }
rodar() {
  if $DRY_RUN; then info "[dry-run] $*"; else "$@"; fi
}

command -v aws >/dev/null || erro "aws CLI não encontrado"

# A verificação também roda sozinha (--verificar): é read-only e serve para conferir a
# qualquer momento se sobrou recurso cobrando, sem destruir nada.
verificar() {
  log "Verificando recursos que geram custo em $REGION"
  local falhou=0
  checar() {
    local rotulo="$1"; shift
    local saida; saida=$("$@" 2>/dev/null || echo "erro")
    # ${#rotulo} conta caracteres; %-22s do printf conta bytes, e desalinha em
    # rótulos acentuados. O padding é calculado à mão por isso.
    local pad=$(( 22 - ${#rotulo} )); [ "$pad" -lt 1 ] && pad=1
    if [ -z "$saida" ] || [ "$saida" = "None" ] || [ "$saida" = "[]" ]; then
      printf '    ok      %s%*s nenhum\n' "$rotulo" "$pad" ""
    else
      printf '    SOBROU  %s%*s %s\n' "$rotulo" "$pad" "" "$saida"; falhou=1
    fi
  }

  checar "clusters EKS"    aws eks list-clusters --region "$REGION" --query 'clusters' --output text
  checar "VPCs"            aws ec2 describe-vpcs --region "$REGION" --query 'Vpcs[?!IsDefault].VpcId' --output text
  checar "NAT gateways"    aws ec2 describe-nat-gateways --region "$REGION" --filter Name=state,Values=available,pending --query 'NatGateways[].NatGatewayId' --output text
  checar "Elastic IPs"     aws ec2 describe-addresses --region "$REGION" --query 'Addresses[].PublicIp' --output text
  checar "instâncias EC2"  aws ec2 describe-instances --region "$REGION" --filters Name=instance-state-name,Values=running,pending,stopped --query 'Reservations[].Instances[].InstanceId' --output text
  checar "NLB/ALB"         aws elbv2 describe-load-balancers --region "$REGION" --query 'LoadBalancers[].LoadBalancerName' --output text
  checar "Classic LB"      aws elb describe-load-balancers --region "$REGION" --query 'LoadBalancerDescriptions[].LoadBalancerName' --output text
  checar "volumes EBS"     aws ec2 describe-volumes --region "$REGION" --query 'Volumes[].VolumeId' --output text
  $MANTER_ECR || checar "repositórios ECR" aws ecr describe-repositories --region "$REGION" --query 'repositories[].repositoryName' --output text

  echo
  if [ "$falhou" = "0" ]; then
    log "Nada cobrando em $REGION."
    info "O bucket S3 do state do Terraform permanece, de propósito — é onde o state mora."
    return 0
  fi
  log "Sobrou recurso — veja as linhas marcadas com SOBROU acima."
  info "Alguns recursos demoram a sumir: espere 1-2 min e rode --verificar de novo."
  return 1
}

if $SO_VERIFICAR; then
  verificar
  exit $?
fi

# ---------------------------------------------------------------- plano e confirmação

log "Plano de destruição"
info "região ......... $REGION"
info "namespace ...... $NAMESPACE"
$SO_APP && info "escopo ......... só a aplicação (cluster preservado)" \
        || info "escopo ......... ambiente inteiro (cluster, VPC, NAT, IAM)"
$MANTER_ECR && info "ECR ............ preservado" \
            || { $SO_APP || info "ECR ............ repositório $ECR_REPO será apagado"; }

if ! $DRY_RUN && ! $ASSUME_YES; then
  printf '\nIsto destrói recursos de verdade. Digite "destruir" para confirmar: '
  read -r resposta
  [ "$resposta" = "destruir" ] || { echo "cancelado"; exit 1; }
fi

# ------------------------------------------------------- 1. objetos do Kubernetes

log "1/6  Removendo objetos do Kubernetes"
if ! command -v kubectl >/dev/null; then
  info "kubectl não encontrado — pulando"
elif ! kubectl cluster-info >/dev/null 2>&1; then
  # Cluster inalcançável não impede o resto: pode já ter sido destruído antes.
  info "cluster inalcançável — pulando (já destruído, ou kubeconfig/IP fora do CIDR)"
else
  if [ -f "$MANIFESTO" ]; then
    rodar kubectl delete -f "$MANIFESTO" --ignore-not-found
  else
    info "manifesto não encontrado em $MANIFESTO — apagando por namespace"
    rodar kubectl delete namespace "$NAMESPACE" --ignore-not-found
  fi
  # O Secret é criado por comando, fora do manifesto: sai à parte.
  rodar kubectl -n "$NAMESPACE" delete secret kube-news-db --ignore-not-found 2>/dev/null || true
fi

# ------------------------------------------------- 2. esperar o balanceador sumir

log "2/6  Aguardando o balanceador e as ENIs desaparecerem"
if $DRY_RUN; then
  info "[dry-run] verificaria elbv2/elb e ENIs 'ELB net/*' até zerar"
else
  for tentativa in $(seq 1 40); do
    NLB=$(aws elbv2 describe-load-balancers --region "$REGION" \
            --query 'length(LoadBalancers)' --output text 2>/dev/null || echo 0)
    CLB=$(aws elb describe-load-balancers --region "$REGION" \
            --query 'length(LoadBalancerDescriptions)' --output text 2>/dev/null || echo 0)
    ENI=$(aws ec2 describe-network-interfaces --region "$REGION" \
            --filters 'Name=description,Values=ELB net/*,ELB app/*' \
            --query 'length(NetworkInterfaces)' --output text 2>/dev/null || echo 0)
    if [ "$NLB" = "0" ] && [ "$CLB" = "0" ] && [ "$ENI" = "0" ]; then
      info "balanceadores e ENIs liberados"
      break
    fi
    info "aguardando... (lb=$NLB clb=$CLB eni=$ENI) tentativa $tentativa/40"
    sleep 15
    [ "$tentativa" = "40" ] && erro "balanceador ainda existe após ~10 min.
  Prosseguir agora faria o terraform destroy falhar com DependencyViolation.
  Investigue com: aws elbv2 describe-load-balancers --region $REGION"
  done
fi

if $SO_APP; then
  log "Concluído (escopo --so-app)"
  info "cluster preservado; o balanceador, que é o custo por hora, foi removido"
  exit 0
fi

# ------------------------------------------------------------- 3. terraform destroy

log "3/6  terraform destroy"
if [ ! -d "$TF_DIR" ]; then
  info "diretório $TF_DIR não existe — pulando"
elif ! command -v terraform >/dev/null; then
  info "terraform não encontrado — pulando"
else
  # A variável não tem default de propósito (esquecer deve falhar o plan, não abrir o
  # endpoint para 0.0.0.0/0). No destroy o valor é irrelevante, mas precisa existir,
  # senão o comando trava num prompt interativo.
  if [ -z "${TF_VAR_public_access_cidrs:-}" ] && [ ! -f "$TF_DIR/local.auto.tfvars" ]; then
    MEU_IP=$(curl -s -m 10 https://checkip.amazonaws.com || echo "")
    if [ -n "$MEU_IP" ]; then
      export TF_VAR_public_access_cidrs="[\"$MEU_IP/32\"]"
      info "TF_VAR_public_access_cidrs definido a partir do IP atual ($MEU_IP/32)"
    else
      erro "não consegui descobrir o IP público; defina TF_VAR_public_access_cidrs e repita"
    fi
  fi
  if $DRY_RUN; then
    info "[dry-run] cd $TF_DIR && terraform init && terraform destroy -auto-approve"
  else
    ( cd "$TF_DIR"
      [ -d .terraform ] || terraform init -input=false
      terraform destroy -auto-approve )
  fi
fi

# ----------------------------------------------------------------------- 4. ECR

log "4/6  Repositório ECR"
if $MANTER_ECR; then
  info "preservado por --manter-ecr"
elif $DRY_RUN; then
  info "[dry-run] aws ecr delete-repository --repository-name $ECR_REPO --force"
elif aws ecr describe-repositories --repository-names "$ECR_REPO" --region "$REGION" >/dev/null 2>&1; then
  aws ecr delete-repository --repository-name "$ECR_REPO" --region "$REGION" --force >/dev/null
  info "repositório $ECR_REPO apagado"
else
  info "repositório $ECR_REPO não existe"
fi

# -------------------------------------------------------------- 5. rastros locais

log "5/6  Limpando rastros locais"
CTX="kube-news-dev"
if command -v kubectl >/dev/null && kubectl config get-contexts "$CTX" >/dev/null 2>&1; then
  rodar kubectl config delete-context "$CTX" >/dev/null 2>&1 || true
  info "contexto $CTX removido do kubeconfig"
fi
if [ -x "$RAIZ/scripts/registrar-hosts.sh" ]; then
  if $DRY_RUN; then
    info "[dry-run] ./scripts/registrar-hosts.sh --remove"
  else
    "$RAIZ/scripts/registrar-hosts.sh" --remove || true
  fi
fi
if command -v docker >/dev/null; then
  CONTA=$(aws sts get-caller-identity --query Account --output text 2>/dev/null || echo "")
  if [ -n "$CONTA" ]; then
    REGISTRY="$CONTA.dkr.ecr.$REGION.amazonaws.com"
    if $DRY_RUN; then
      info "[dry-run] docker logout $REGISTRY"
    else
      docker logout "$REGISTRY" >/dev/null 2>&1 || true
      info "logout do ECR (credencial sai de ~/.docker/config.json)"
    fi
  fi
fi

# ------------------------------------------------------------------ 6. verificação

log "6/6  Verificando que não sobrou nada cobrando"
if $DRY_RUN; then
  info "[dry-run] checaria eks, vpc, nat, eip, ec2, elb/elbv2, ebs, ecr"
  exit 0
fi

verificar
