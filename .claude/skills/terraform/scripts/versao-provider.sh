#!/usr/bin/env bash
# Consulta o registry da HashiCorp e imprime a última versão de cada provider
# pedido, mais um bloco required_providers pronto para colar.
#
# Uso:
#   versao-provider.sh aws                    # assume namespace hashicorp
#   versao-provider.sh aws kubernetes helm
#   versao-provider.sh hashicorp/aws cloudflare/cloudflare
set -uo pipefail

if [ $# -eq 0 ]; then
  cat >&2 <<'EOF'
uso: versao-provider.sh <provider> [provider...]

  versao-provider.sh aws
  versao-provider.sh aws kubernetes helm
  versao-provider.sh hashicorp/aws cloudflare/cloudflare

O namespace é opcional; sem ele, assume-se "hashicorp".
EOF
  exit 2
fi

command -v curl >/dev/null 2>&1 || { echo "erro: curl não encontrado" >&2; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "erro: python3 não encontrado" >&2; exit 1; }

falhou=0
declare -a nomes=() fontes=() versoes=()

for arg in "$@"; do
  case "$arg" in
    */*) fonte="$arg" ;;
    *)   fonte="hashicorp/$arg" ;;
  esac
  nome="${fonte#*/}"

  resposta=$(curl -fsS --max-time 15 "https://registry.terraform.io/v1/providers/${fonte}" 2>/dev/null)
  if [ -z "$resposta" ]; then
    echo "FALHA  ${fonte}: não foi possível consultar o registry (sem rede ou provider inexistente)" >&2
    falhou=1
    continue
  fi

  versao=$(printf '%s' "$resposta" | python3 -c 'import sys,json; print(json.load(sys.stdin).get("version",""))' 2>/dev/null)
  if [ -z "$versao" ]; then
    echo "FALHA  ${fonte}: resposta do registry sem campo de versão" >&2
    falhou=1
    continue
  fi

  echo "${fonte} -> ${versao}"
  nomes+=("$nome"); fontes+=("$fonte"); versoes+=("$versao")
done

if [ ${#versoes[@]} -gt 0 ]; then
  echo
  echo "Bloco para versions.tf:"
  echo
  echo "terraform {"
  echo '  required_version = ">= 1.9"'
  echo
  echo "  required_providers {"
  for i in "${!nomes[@]}"; do
    # ~> na minor: aceita patches, barra minor/major.
    minor=$(printf '%s' "${versoes[$i]}" | cut -d. -f1,2)
    printf '    %s = {\n' "${nomes[$i]}"
    printf '      source  = "%s"\n' "${fontes[$i]}"
    printf '      version = "~> %s"\n' "$minor"
    printf '    }\n'
  done
  echo "  }"
  echo "}"
fi

if [ $falhou -ne 0 ]; then
  echo >&2
  echo "Algum provider não pôde ser consultado. Não invente a versão de memória:" >&2
  echo "consulte https://registry.terraform.io/providers/<namespace>/<nome>/latest via WebFetch." >&2
  exit 1
fi
