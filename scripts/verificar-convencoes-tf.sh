#!/usr/bin/env bash
#
# Verifica as duas convenções de Terraform que o projeto trata como inegociáveis.
# Somente leitura: não roda terraform, não toca em state, não altera arquivo nenhum.
#
# Regras (só estas duas, de propósito — isto não é um validador geral de Terraform;
# um script que dispara falso positivo deixa de ser rodado):
#
#   1. Módulos são próprios e locais. Todo `source` de bloco `module` sob
#      terraform/environments/** aponta para ../../modules/. Nada de registry, Git ou URL:
#      módulo de terceiro muda embaixo do projeto e leva junto o que a gente não escreveu.
#   2. Ambiente é pasta, nunca workspace. `terraform workspace` e `terraform.workspace`
#      compartilham um backend entre ambientes e escondem em qual deles o comando roda —
#      um `destroy` no workspace errado tem a mesma cara de um `destroy` no certo.
#
# Uso:
#   ./scripts/verificar-convencoes-tf.sh          # 0 se tudo passa, 1 se algo viola
#
# Variáveis: RAIZ_TF (terraform), diretório varrido pelas duas regras.

set -euo pipefail

RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RAIZ_TF="${RAIZ_TF:-$RAIZ/terraform}"

log()  { printf '\n\033[1m%s\033[0m\n' "$*"; }
info() { printf '    %s\n' "$*"; }
erro() { printf 'erro: %s\n' "$*" >&2; exit 2; }

# ${#rotulo} conta caracteres; %-NNs do printf conta bytes, e desalinha em rótulos
# acentuados. O padding é calculado à mão pelo mesmo motivo que em destruir-tudo.sh.
resultado() {
  local estado="$1" rotulo="$2"
  local pad=$(( 34 - ${#rotulo} )); [ "$pad" -lt 1 ] && pad=1
  printf '    %-7s %s%*s\n' "$estado" "$rotulo" "$pad" ""
}

[ -d "$RAIZ_TF" ] || erro "diretório de Terraform não encontrado: $RAIZ_TF"

falhou=0

log "Verificando convenções de Terraform em ${RAIZ_TF#$RAIZ/}"

# ------------------------------------------------- regra 1: origem dos módulos
# Só interessa o `source` de bloco `module`. O `source = "hashicorp/aws"` dentro de
# required_providers é outra coisa e não pode contar como violação — por isso a busca é
# ancorada em `module "` e olha o `source` que vem depois, dentro do mesmo bloco.
rotulo="módulos locais em environments/"
violacoes_modulo=""

if [ -d "$RAIZ_TF/environments" ]; then
  while IFS= read -r arquivo; do
    # awk mantém o estado do bloco: entra em `module "x" {`, sai no `}` da coluna 1.
    saida=$(awk '
      /^[[:space:]]*module[[:space:]]+"/ { dentro = 1 }
      dentro && /^[[:space:]]*source[[:space:]]*=/ {
        linha = $0
        sub(/^[[:space:]]*source[[:space:]]*=[[:space:]]*/, "", linha)
        gsub(/"/, "", linha)
        if (linha !~ /^\.\.\/\.\.\/modules\//) {
          printf "%s:%d: %s\n", FILENAME, FNR, linha
        }
      }
      dentro && /^\}/ { dentro = 0 }
    ' "$arquivo")
    [ -n "$saida" ] && violacoes_modulo+="$saida"$'\n'
  done < <(find "$RAIZ_TF/environments" -type f -name '*.tf')
fi

if [ -z "$violacoes_modulo" ]; then
  resultado "ok" "$rotulo"
else
  resultado "VIOLADO" "$rotulo"
  while IFS= read -r linha; do
    [ -n "$linha" ] && info "  ${linha#$RAIZ/}"
  done <<< "$violacoes_modulo"
  info "  módulo precisa vir de ../../modules/ — nunca de registry, Git ou URL"
  falhou=1
fi

# ------------------------------------------------- regra 2: ausência de workspaces
rotulo="ambientes por pasta (sem workspace)"
violacoes_ws=$(
  grep -rn -e 'terraform[[:space:]]\+workspace' -e 'terraform\.workspace' \
    --include='*.tf' --include='*.tfvars' --include='*.sh' \
    "$RAIZ_TF" "$RAIZ/scripts" 2>/dev/null \
    | grep -v "^$RAIZ/scripts/$(basename "$0"):" || true
)

if [ -z "$violacoes_ws" ]; then
  resultado "ok" "$rotulo"
else
  resultado "VIOLADO" "$rotulo"
  while IFS= read -r linha; do
    [ -n "$linha" ] && info "  ${linha#$RAIZ/}"
  done <<< "$violacoes_ws"
  info "  cada ambiente é uma pasta em terraform/environments/ — workspace não"
  falhou=1
fi

echo
if [ "$falhou" = "0" ]; then
  log "Convenções respeitadas."
  exit 0
fi
log "Convenção violada — veja as linhas marcadas com VIOLADO acima."
exit 1
