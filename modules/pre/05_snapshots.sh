#!/usr/bin/env bash
# =============================================================================
# Politica de snapshots (Snapper): guardar bastante historico sem lotar os discos.
#
# Os limites sao FAIXAS "min-max": na limpeza (snapper-cleanup.timer, de hora em hora)
# o Snapper mantem ate o maximo; se o espaco livre do disco cair abaixo de FREE_LIMIT,
# apaga os mais antigos ate chegar no minimo. Funciona sem quotas do Btrfs.
#
#   root        -> pre/post de cada pacman (snap-pac) + 1 por dia; sem horarios
#   home        -> configuracoes e credenciais; ~/.cache vira subvolume proprio
#                  (cache muda o tempo todo e nao precisa estar nos snapshots)
#   workspace   -> projetos e documentos (SSD Workspace): historico mais longo
#   development -> SDKs/emuladores/apps Wine: so snapshots manuais
#
# So ajusta as configs que existirem. Idempotente.
# Uso: sudo bash modules/pre/05_snapshots.sh --user <usuario> [--dry-run]
# =============================================================================
set -Eeuo pipefail
trap 'echo "[ERRO] falhou na linha $LINENO: $BASH_COMMAND" >&2' ERR

TARGET_USER="${SUDO_USER:-}"
DRY_RUN=false
while [[ "$#" -gt 0 ]]; do
  case $1 in
  --user) shift; TARGET_USER="$1" ;;
  --dry-run) DRY_RUN=true ;;
  *) echo "Parametro desconhecido: $1" >&2; exit 1 ;;
  esac
  shift
done

FREE_LIMIT="0.25" # manter pelo menos 25% do disco livre
COMMON="TIMELINE_CLEANUP=yes NUMBER_CLEANUP=yes EMPTY_PRE_POST_CLEANUP=yes FREE_LIMIT=$FREE_LIMIT \
TIMELINE_LIMIT_QUARTERLY=0 TIMELINE_LIMIT_YEARLY=0"

declare -A POLICY=(
  [root]="TIMELINE_CREATE=yes TIMELINE_LIMIT_HOURLY=0 TIMELINE_LIMIT_DAILY=2-5 TIMELINE_LIMIT_WEEKLY=0-2 TIMELINE_LIMIT_MONTHLY=0 NUMBER_LIMIT=4-10 NUMBER_LIMIT_IMPORTANT=2-4"
  [home]="TIMELINE_CREATE=yes TIMELINE_LIMIT_HOURLY=2-6 TIMELINE_LIMIT_DAILY=3-7 TIMELINE_LIMIT_WEEKLY=0-2 TIMELINE_LIMIT_MONTHLY=0 NUMBER_LIMIT=2-6 NUMBER_LIMIT_IMPORTANT=2-4"
  [workspace]="TIMELINE_CREATE=yes TIMELINE_LIMIT_HOURLY=4-12 TIMELINE_LIMIT_DAILY=3-7 TIMELINE_LIMIT_WEEKLY=1-4 TIMELINE_LIMIT_MONTHLY=0-2 NUMBER_LIMIT=2-10 NUMBER_LIMIT_IMPORTANT=2-4"
  [development]="TIMELINE_CREATE=no TIMELINE_LIMIT_HOURLY=0 TIMELINE_LIMIT_DAILY=0 TIMELINE_LIMIT_WEEKLY=0 TIMELINE_LIMIT_MONTHLY=0 NUMBER_LIMIT=2-5 NUMBER_LIMIT_IMPORTANT=2-5"
)
KEYS='TIMELINE_CREATE|TIMELINE_LIMIT_(HOURLY|DAILY|WEEKLY|MONTHLY)|NUMBER_LIMIT|NUMBER_LIMIT_IMPORTANT|FREE_LIMIT'

die() { echo -e "\n[ERRO] $*" >&2; exit 1; }
run() { if $DRY_RUN; then echo "  [dry-run] $*"; else "$@"; fi; }
show_cfg() { snapper --csvout -c "$1" get-config | grep -E "^($KEYS)," | tr ',\n' '= '; }

[[ $EUID -eq 0 ]] || die "Execute com sudo."
command -v snapper &>/dev/null || { echo "Snapper nao instalado. Pulando politica de snapshots."; exit 0; }
$DRY_RUN && echo "MODO DRY-RUN: nada sera alterado."

echo "=== Politica de snapshots ==="
CONFIGS="$(snapper --csvout list-configs 2>/dev/null | tail -n +2 | cut -d, -f1)"
for cfg in root home workspace development; do
  grep -qx "$cfg" <<<"$CONFIGS" || { echo "-- $cfg: config inexistente, pulando"; continue; }
  echo "-- $cfg"
  echo "   antes:  $(show_cfg "$cfg")"
  # shellcheck disable=SC2086
  run snapper -c "$cfg" set-config ${POLICY[$cfg]} $COMMON
  $DRY_RUN || echo "   depois: $(show_cfg "$cfg")"
done

# ~/.cache como subvolume proprio: fica fora dos snapshots da home
if grep -qx home <<<"$CONFIGS" && [[ -n "$TARGET_USER" && "$TARGET_USER" != root ]]; then
  USER_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
  CACHE="$USER_HOME/.cache"
  echo "-- $CACHE fora dos snapshots da home"
  if [[ -L "$CACHE" ]] || mountpoint -q "$CACHE" 2>/dev/null; then
    echo "   e symlink/ponto de montagem: pulando"
  elif [[ "$(stat -f -c %T "$USER_HOME")" != btrfs ]]; then
    echo "   HOME nao esta em Btrfs: pulando"
  elif [[ -d "$CACHE" && "$(stat -c %i "$CACHE")" == 256 ]]; then
    echo "   ja e um subvolume"
  else
    NEW="$CACHE.subvol-new"; OLD="$CACHE.pre-subvol"
    [[ ! -e "$NEW" && ! -e "$OLD" ]] || die "$NEW ou $OLD ja existe (execucao anterior interrompida?)."
    run btrfs subvolume create "$NEW"
    run chown "$TARGET_USER:$TARGET_USER" "$NEW"
    run chmod 755 "$NEW"
    if [[ -d "$CACHE" ]]; then
      # reflink: copia instantanea e sem ocupar espaco extra (mesmo sistema de arquivos)
      run cp -a --reflink=always "$CACHE/." "$NEW/"
      run mv "$CACHE" "$OLD"
    fi
    run mv "$NEW" "$CACHE"
    [[ -e "$OLD" ]] && run rm -rf -- "$OLD"
    echo "   ~/.cache agora e um subvolume (excluido dos snapshots da home)"
  fi
fi

echo
echo "Limpeza aplicada pelo snapper-cleanup.timer (de hora em hora)."
