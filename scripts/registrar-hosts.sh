#!/usr/bin/env bash
#
# Registra o load balancer da aplicação no /etc/hosts, para acessar o frontend por
# um nome amigável sem ter domínio registrado.
#
# O hostname que a AWS dá ao balanceador muda toda vez que o Service é recriado, e os
# IPs por trás dele mudam junto. Editar o /etc/hosts na mão depois de cada recriação é
# onde nasce o erro clássico: o nome resolve para um IP que não existe mais, o navegador
# dá timeout, e parece que a aplicação caiu.
#
# Este script sempre relê o endereço atual do Service e reescreve o bloco inteiro.
#
# Uso:
#   ./scripts/registrar-hosts.sh                      # kubenews-ladis.com
#   ./scripts/registrar-hosts.sh app.exemplo.local    # outro nome
#   ./scripts/registrar-hosts.sh --remove             # remove o bloco
#   ./scripts/registrar-hosts.sh --dry-run            # mostra o que faria
#
# Variáveis: NAMESPACE (kube-news), SERVICE (kube-news), HOSTS_FILE (/etc/hosts)

set -euo pipefail

NAMESPACE="${NAMESPACE:-kube-news}"
SERVICE="${SERVICE:-kube-news}"
HOSTS_FILE="${HOSTS_FILE:-/etc/hosts}"
MARCADOR_INICIO="# >>> kube-news — gerado por scripts/registrar-hosts.sh"
MARCADOR_FIM="# <<< kube-news"

HOSTNAME_ALVO="kubenews-ladis.com"
DRY_RUN=false
REMOVER=false

for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=true ;;
    --remove)  REMOVER=true ;;
    -h|--help) sed -n '2,20p' "$0" | sed 's/^# \?//'; exit 0 ;;
    -*)        echo "erro: opção desconhecida '$arg'" >&2; exit 2 ;;
    *)         HOSTNAME_ALVO="$arg" ;;
  esac
done

log()  { printf '%s\n' "$*"; }
erro() { printf 'erro: %s\n' "$*" >&2; exit 1; }

# Escreve no /etc/hosts. Sem sudo quando o arquivo já é gravável (caso do --dry-run
# apontando para um arquivo de teste via HOSTS_FILE).
escrever() {
  local conteudo="$1"
  if $DRY_RUN; then
    log "--- dry-run: o bloco abaixo seria gravado em $HOSTS_FILE ---"
    printf '%s\n' "$BLOCO"
    return 0
  fi
  if [ -w "$HOSTS_FILE" ]; then
    printf '%s\n' "$conteudo" > "$HOSTS_FILE"
  else
    log "==> precisa de sudo para escrever em $HOSTS_FILE"
    printf '%s\n' "$conteudo" | sudo tee "$HOSTS_FILE" >/dev/null
  fi
}

# Remove o(s) bloco(s) anterior(es). Reescrever é mais seguro que acrescentar: entrada
# duplicada do mesmo nome com IP velho é resolvida antes da nova e produz timeout
# silencioso.
#
# Casamento literal com awk, não sed: os marcadores contêm '/' (em
# "scripts/registrar-hosts.sh"), que quebraria o delimitador de endereço do sed. O
# resultado seria pior que um erro — blocos acumulando a cada execução.
sem_bloco() {
  awk -v ini="$MARCADOR_INICIO" -v fim="$MARCADOR_FIM" '
    index($0, ini) == 1 { dentro = 1; next }
    dentro == 1 && index($0, fim) == 1 { dentro = 0; next }
    dentro == 0 { print }
  ' "$HOSTS_FILE"
}

[ -f "$HOSTS_FILE" ] || erro "$HOSTS_FILE não existe"

if $REMOVER; then
  if ! grep -qF "$MARCADOR_INICIO" "$HOSTS_FILE"; then
    log "nada a remover: nenhum bloco kube-news em $HOSTS_FILE"
    exit 0
  fi
  escrever "$(sem_bloco)"
  log "bloco removido de $HOSTS_FILE"
  exit 0
fi

command -v kubectl >/dev/null || erro "kubectl não encontrado"

log "==> lendo o endereço do Service $NAMESPACE/$SERVICE"
LB=$(kubectl -n "$NAMESPACE" get svc "$SERVICE" \
       -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)

if [ -z "$LB" ]; then
  # Sem hostname: ou o Service não é LoadBalancer, ou o balanceador ainda não ficou
  # pronto (leva 1-3 min), ou o Service não existe.
  IP_DIRETO=$(kubectl -n "$NAMESPACE" get svc "$SERVICE" \
                -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
  [ -n "$IP_DIRETO" ] || erro "Service $NAMESPACE/$SERVICE sem endereço externo.
  Verifique com: kubectl -n $NAMESPACE get svc $SERVICE
  Se o tipo for ClusterIP, use port-forward em vez deste script:
    kubectl -n $NAMESPACE port-forward svc/$SERVICE 8080:80"
  IPS="$IP_DIRETO"
else
  log "    load balancer: $LB"
  log "==> resolvendo os IPs"
  IPS=$(getent ahostsv4 "$LB" 2>/dev/null | awk '{print $1}' | sort -u || true)
  [ -n "$IPS" ] || erro "o nome $LB não resolve.
  Se o Service foi recriado agora, aguarde a propagação do DNS e tente de novo."
fi

# O balanceador tem um IP por AZ. Registrar todos preserva o failover: se uma zona cair,
# o resolvedor local tenta o endereço seguinte.
QTD=$(printf '%s\n' "$IPS" | wc -l | tr -d ' ')
log "    $QTD IP(s): $(printf '%s ' $IPS)"

BLOCO="$MARCADOR_INICIO"
BLOCO+=$'\n'"# gerado em $(date '+%Y-%m-%d %H:%M:%S') a partir de ${LB:-$SERVICE}"
BLOCO+=$'\n'"# Os IPs mudam quando o Service é recriado — rode este script de novo."
while read -r ip; do
  [ -n "$ip" ] && BLOCO+=$'\n'"$ip $HOSTNAME_ALVO"
done <<< "$IPS"
BLOCO+=$'\n'"$MARCADOR_FIM"

escrever "$(sem_bloco)"$'\n'"$BLOCO"

if $DRY_RUN; then
  log "==> dry-run: nada foi alterado"
  exit 0
fi

log "==> registrado: http://$HOSTNAME_ALVO"

# Validação: ping não serve aqui — balanceador da AWS não responde a ICMP, e o
# 100% packet loss faria parecer que deu errado. O teste válido é TCP na porta 80.
if command -v curl >/dev/null; then
  CODE=$(curl -s -o /dev/null -m 10 -w '%{http_code}' "http://$HOSTNAME_ALVO/" || echo 000)
  if [ "$CODE" = "200" ]; then
    log "    validado: HTTP $CODE"
  else
    log "    atenção: HTTP $CODE — o balanceador pode levar 1-3 min para aceitar tráfego."
    log "    tente de novo com: curl -I http://$HOSTNAME_ALVO"
  fi
fi
