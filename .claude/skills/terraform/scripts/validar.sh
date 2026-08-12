#!/usr/bin/env bash
# Valida um projeto Terraform: formatação, init/validate por diretório e
# conformidade com as regras do projeto (sem workspaces, sem módulo de comunidade).
#
# Uso: validar.sh [diretorio]   (default: diretório atual)
set -uo pipefail

raiz="${1:-.}"
[ -d "$raiz" ] || { echo "erro: '$raiz' não é um diretório" >&2; exit 2; }
raiz=$(cd "$raiz" && pwd)

falhas=0
oks=0

secao() { echo; echo "=== $1 ==="; }

# ---------------------------------------------------------------- fmt
secao "terraform fmt"
if ! command -v terraform >/dev/null 2>&1; then
  echo "AVISO  terraform não está instalado — pulando fmt/init/validate."
  echo "       As checagens de conformidade abaixo ainda rodam."
  sem_terraform=1
else
  sem_terraform=0
  if terraform -chdir="$raiz" fmt -check -recursive >/dev/null 2>&1; then
    echo "OK     tudo formatado"
    oks=$((oks + 1))
  else
    echo "FALHA  arquivos fora do padrão:"
    terraform -chdir="$raiz" fmt -check -recursive 2>/dev/null | sed 's/^/       /'
    echo "       corrija com: terraform -chdir=$raiz fmt -recursive"
    falhas=$((falhas + 1))
  fi
fi

# ------------------------------------------------- init -backend=false + validate
if [ "$sem_terraform" -eq 0 ]; then
  secao "terraform validate"
  mapfile -t dirs < <(
    find "$raiz" -name '*.tf' -not -path '*/.terraform/*' -printf '%h\n' 2>/dev/null | sort -u
  )
  if [ ${#dirs[@]} -eq 0 ]; then
    echo "AVISO  nenhum arquivo .tf encontrado em $raiz"
  fi
  for d in "${dirs[@]}"; do
    rel="${d#$raiz/}"; [ "$rel" = "$d" ] && rel="."
    if saida=$(terraform -chdir="$d" init -backend=false -input=false -no-color 2>&1) &&
       saida=$(terraform -chdir="$d" validate -no-color 2>&1); then
      echo "OK     $rel"
      oks=$((oks + 1))
    else
      echo "FALHA  $rel"
      printf '%s\n' "$saida" | sed 's/^/       /'
      falhas=$((falhas + 1))
    fi
  done
fi

# ------------------------------------------------------- conformidade: workspaces
secao "regra: ambientes em pastas (sem workspaces)"
ws=$(grep -rnE 'terraform\.workspace|terraform +workspace +(new|select)' \
      --include='*.tf' --include='*.tfvars' --include='*.sh' --include='*.yml' --include='*.yaml' \
      "$raiz" 2>/dev/null | grep -v '/\.terraform/')
if [ -z "$ws" ]; then
  echo "OK     nenhum uso de workspace"
  oks=$((oks + 1))
else
  echo "FALHA  workspaces em uso — separe os ambientes em pastas (environments/<nome>/):"
  printf '%s\n' "$ws" | sed "s|^$raiz/|       |"
  falhas=$((falhas + 1))
fi

# --------------------------------------------- conformidade: módulos de comunidade
secao "regra: sem módulos de comunidade"
# Só interessa o "source" DENTRO de um bloco module — o de required_providers
# também se chama source e não tem nada a ver com esta regra.
# source válido: caminho relativo (./ ou ../) ou git:: de repositório próprio.
externos=$(find "$raiz" -name '*.tf' -not -path '*/.terraform/*' -print0 2>/dev/null \
  | xargs -0 -r awk '
      FNR == 1 { dentro = 0; nivel = 0 }
      /^[[:space:]]*module[[:space:]]+"/ { dentro = 1; nivel = 0 }
      dentro {
        n = gsub(/{/, "{") - gsub(/}/, "}")
        nivel += n
        if (match($0, /^[[:space:]]*source[[:space:]]*=[[:space:]]*"[^"]+"/)) {
          linha = $0
          sub(/^[[:space:]]+/, "", linha)
          if (linha !~ /source[[:space:]]*=[[:space:]]*"\.{1,2}\// &&
              linha !~ /source[[:space:]]*=[[:space:]]*"git::/) {
            print FILENAME ":" FNR ": " linha
          }
        }
        if (nivel <= 0) dentro = 0
      }
    ')
if [ -z "$externos" ]; then
  echo "OK     todos os module.source são locais ou de repositório próprio"
  oks=$((oks + 1))
else
  echo "FALHA  module.source externo — reescreva como módulo próprio em modules/:"
  printf '%s\n' "$externos" | sed "s|^$raiz/|       |"
  falhas=$((falhas + 1))
fi

# ------------------------------------------------------------------- resumo
secao "resumo"
echo "$oks checagem(ns) OK, $falhas falha(s)"
[ "$falhas" -eq 0 ] || exit 1
