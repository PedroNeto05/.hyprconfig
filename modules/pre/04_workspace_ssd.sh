#!/usr/bin/env bash
# =============================================================================
# SSD secundario "Workspace" (opcional)
#
# Se existir um SEGUNDO SSD VAZIO (sem particoes nem sistema de arquivos), pergunta
# se ele deve virar o "Workspace": um Btrfs independente do disco do sistema que
# guarda projetos, documentos, SDKs, emuladores, caches, jogos e os dados do Docker.
# Os caminhos de sempre (~/code, ~/Documents, ~/Android, /var/lib/docker...) continuam
# os mesmos: bind mounts/montagens no mesmo lugar e symlinks para dados internos.
#
# - Nada e formatado sem confirmacao digitada (FORMATAR <serie>).
# - Se o Workspace ja existir, ou nao houver SSD vazio, nao faz nada.
# - Em sistema ja em uso, copia os dados existentes (rsync + verificacao por checksum)
#   e guarda os originais em ~/.pre-ssd2 (removidos manualmente depois de validar).
# - Sem o SSD (desconectado/falha) o sistema inicia normalmente (nofail); os pontos de
#   montagem ficam vazios e imutaveis (chattr +i) e Docker/containerd nao iniciam.
#
# Uso (chamado pelo 02_environment.sh):
#   sudo bash modules/pre/04_workspace_ssd.sh --user <usuario> [--dry-run] [--device /dev/X]
#     --dry-run   mostra tudo que faria, sem alterar nada
#     --device    usa este disco em vez de detectar (ainda precisa estar vazio)
# =============================================================================
set -Eeuo pipefail
trap 'echo "[ERRO] falhou na linha $LINENO: $BASH_COMMAND" >&2' ERR

DOTFILES_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
TARGET_USER="${SUDO_USER:-}"
DRY_RUN=false
FORCE_DEVICE=""

while [[ "$#" -gt 0 ]]; do
  case $1 in
  --user) shift; TARGET_USER="$1" ;;
  --dry-run) DRY_RUN=true ;;
  --device) shift; FORCE_DEVICE="$1" ;;
  *) echo "Parametro desconhecido: $1" >&2; exit 1 ;;
  esac
  shift
done

# ----------------------------------------------------------------------------- layout
LABEL="Workspace"
OPTS="rw,noatime,compress=zstd:3,ssd,discard=async,space_cache=v2"
EXTRA="nofail,x-systemd.device-timeout=10s"
HIDE="x-gvfs-hide" # esconde a montagem da barra lateral do gerenciador de arquivos

# Subvolume -> ponto de montagem (relativo ao Workspace; "." = o proprio Workspace)
SUBVOL_MOUNTS=("@workspace|." "@development|Development" "@cache|Cache" "@games|Games")

# Bind mounts: caminho no HOME | destino no Workspace | opcao de CoW
# (nocow = destino sem CoW; nocow-avd = so as subpastas avd* sem CoW)
BINDS=(
  "code|code|" "Projects|Projects|" "bancada|bancada|" "notes|notes|"
  "Documents|Documents|" "Downloads|Downloads|" "Pictures|Pictures|"
  "Videos|Videos|" "Music|Music|" "models|models|"
  "Android|Development/Android|nocow-avd"
  ".android/avd|Development/Emulators/avd|nocow"
  ".var/app/com.usebottles.bottles/data/bottles|Development/Bottles|"
  "Games|Games|"
  ".var/app/org.prismlauncher.PrismLauncher/data/PrismLauncher|Games/PrismLauncher|"
)

# Symlinks (dados internos de ferramentas): caminho no HOME | destino no Workspace
SYMLINKS=(
  ".gradle/caches|Cache/gradle/caches"
  ".gradle/wrapper|Cache/gradle/wrapper"
  ".platformio/packages|Development/PlatformIO/packages"
  ".platformio/.cache|Cache/platformio"
  ".cache/ms-playwright|Cache/ms-playwright"
)
# Modelos do ditado por voz, so na variante que usa o voxtype
if [ -d "$DOTFILES_DIR/voxtype" ]; then
  SYMLINKS+=(".local/share/voxtype/models|models/voxtype")
fi

# Dados de sistema montados direto do SSD no mesmo caminho: caminho | subvolume
SYSTEM_MOUNTS=("/var/lib/docker|@docker" "/var/lib/containerd|@containerd")

# ----------------------------------------------------------------------------- utilitarios
die() { echo -e "\n[ERRO] $*" >&2; exit 1; }
step() { echo -e "\n=== $* ==="; }
run() { if $DRY_RUN; then echo "  [dry-run] $*"; else "$@"; fi; }
as_user() { runuser -u "$TARGET_USER" -- "$@"; }

[[ $EUID -eq 0 ]] || die "Execute com sudo."
[[ -n "$TARGET_USER" && "$TARGET_USER" != root ]] || die "Informe o usuario com --user."
USER_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
[[ -d "$USER_HOME" ]] || die "HOME de $TARGET_USER nao encontrado."
WS="$USER_HOME/Workspace"
PRE="$USER_HOME/.pre-ssd2"
STAMP="$(date +%Y%m%d-%H%M%S)"

mount_root_for() { # destino relativo -> ponto de montagem do subvolume que o contem
  case "${1%%/*}" in
  Development | Cache | Games) echo "$WS/${1%%/*}" ;;
  *) echo "$WS" ;;
  esac
}

# ----------------------------------------------------------------------------- deteccao
already_configured() {
  blkid -L "$LABEL" &>/dev/null && return 0
  awk -v t="$WS" 'NF && $1 !~ /^#/ && $2 == t {f=1} END {exit !f}' /etc/fstab
}

# Disco vazio = sem particoes, sem assinaturas alem de uma tabela vazia e sem restos
# de sistema de arquivos no inicio (ex.: NTFS antigo com a tabela de particoes apagada).
disk_is_empty() {
  local dev="$1" sig off loop
  [[ "$(lsblk -nro NAME "$dev" | wc -l)" -eq 1 ]] || return 1
  sig="$(wipefs --no-act --output TYPE --noheadings "$dev" 2>/dev/null | grep -vxE 'gpt|PMBR|dos' || true)"
  [[ -z "$sig" ]] || return 1
  for off in 1048576 2097152; do
    loop="$(losetup --find --show --read-only --offset "$off" "$dev")"
    sig="$(blkid -p -o value -s TYPE "$loop" 2>/dev/null || true)"
    losetup -d "$loop"
    [[ -z "$sig" ]] || return 1
  done
  return 0
}

find_candidates() {
  local root_disk name type rm rota tran
  root_disk="$(lsblk -no PKNAME "$(findmnt -no SOURCE / | sed 's/\[.*//')" | head -1)"
  while read -r name type rm rota tran; do
    [[ "$type" == disk && "$rm" == 0 && "$rota" == 0 && "$tran" != usb ]] || continue
    [[ "$(basename "$name")" != "$root_disk" ]] || continue
    disk_is_empty "$name" && echo "$name"
  done < <(lsblk -dnpo NAME,TYPE,RM,ROTA,TRAN | grep -vE '^/dev/(zram|loop|sr)')
}

describe() { lsblk -dno SIZE,MODEL,SERIAL "$1" | xargs; }

# ----------------------------------------------------------------------------- fstab
fstab_has() { awk -v t="$1" 'NF && $1 !~ /^#/ && $2 == t {f=1} END {exit !f}' /etc/fstab; }

fstab_add() { # linhas como argumentos (comentarios aceitos)
  local new l tgt v
  new="$(mktemp)"; cp /etc/fstab "$new"
  for l in "$@"; do
    if [[ -n "$l" && "$l" != \#* ]]; then
      tgt="$(awk '{print $2}' <<<"$l")"
      if awk -v t="$tgt" 'NF && $1 !~ /^#/ && $2 == t {f=1} END {exit !f}' "$new"; then
        $DRY_RUN || die "Ja existe entrada no fstab para $tgt."
        echo "  [dry-run] aviso: ja existe entrada no fstab para $tgt"
      fi
    fi
    printf '%s\n' "$l" >>"$new"
  done
  v="$(findmnt --verify --tab-file "$new" 2>&1 || true)"
  if ! grep -qE '^(Success, no errors|0 parse errors, 0 errors)' <<<"$v"; then
    echo "$v"; rm -f "$new"
    $DRY_RUN && { echo "  [dry-run] aviso: o fstab resultante nao passaria na verificacao"; return; }
    die "fstab invalido (original intacto)."
  fi
  if $DRY_RUN; then printf '  [dry-run] fstab += %s\n' "$@"; rm -f "$new"; return; fi
  install -m 644 -o root -g root "$new" /etc/fstab; rm -f "$new"
  systemctl daemon-reload
}

fstab_comment_mountpoint() { # comenta entradas ativas de outro disco para o mesmo caminho
  local mp="$1" new
  awk -v t="$mp" 'NF && $1 !~ /^#/ && $2 == t {f=1} END {exit !f}' /etc/fstab || return 0
  new="$(mktemp)"
  awk -v t="$mp" -v s="$STAMP" 'NF && $1 !~ /^#/ && $2 == t {print "# [workspace-ssd " s "] " $0; next} {print}' /etc/fstab >"$new"
  if $DRY_RUN; then echo "  [dry-run] comentar no fstab a entrada atual de $mp"; rm -f "$new"; return; fi
  install -m 644 -o root -g root "$new" /etc/fstab; rm -f "$new"
  systemctl daemon-reload
}

# ----------------------------------------------------------------------------- copia
busy_check() {
  local pat p pid out found=0
  pat="^($(printf '%s|' "$@" | sed -e 's/[.]/\\./g' -e 's/|$//'))(/|$)"
  for p in /proc/[0-9]*; do
    pid="${p#/proc/}"
    [[ "$pid" == "$$" || "$pid" == "$BASHPID" ]] && continue
    out="$({ readlink "$p/cwd"; find "$p/fd" -mindepth 1 -maxdepth 1 -printf '%l\n'; awk '{print $6}' "$p/maps"; } 2>/dev/null || true)"
    if grep -qE "$pat" <<<"$out"; then
      echo "  EM USO: pid $pid ($(cat "$p/comm" 2>/dev/null))"
      found=1
    fi
  done
  [[ $found -eq 0 ]] || die "Feche os programas acima e rode de novo (itens ja migrados sao pulados)."
}

copy_verify() { # origem real -> destino existente sem arquivos
  local src="$1" dst="$2" ns nd diffs
  [[ "$(find "$src" | wc -l)" -eq "$(find "$src" -xdev | wc -l)" ]] || die "$src contem submontagens/subvolumes."
  if $DRY_RUN; then echo "  [dry-run] rsync -aHAXS $src/ -> $dst/ (+ verificacao por checksum)"; return; fi
  rsync -aHAXS --numeric-ids -x --info=stats1 "$src/" "$dst/"
  diffs="$(rsync -aHAXS --numeric-ids -x -c --delete --dry-run --itemize-changes "$src/" "$dst/" | grep -v '^\.d\.\.t' || true)"
  ns="$(find "$src" -xdev | wc -l)"; nd="$(find "$dst" -xdev | wc -l)"
  [[ -z "$diffs" ]] || { printf '%s\n' "$diffs" | sed -n 1,20p; die "Copia de $src difere."; }
  [[ "$ns" -eq "$nd" ]] || die "Contagem de arquivos de $src difere."
  echo "  OK (checksum): $src -> $dst ($ns entradas)"
}

user_dir() { # cria diretorio(s) no HOME/Workspace como o usuario
  if $DRY_RUN; then echo "  [dry-run] mkdir -p $1 (dono $TARGET_USER)"; else as_user mkdir -p "$1"; fi
}

prepare_dest() { # destino ; opcao de CoW ; origem (para nocow-avd)
  local dst="$1" opt="${2:-}" src="${3:-}" d
  user_dir "$dst"
  if ! $DRY_RUN; then
    [[ -z "$(find "$dst" -mindepth 1 ! -type d -print -quit)" ]] || die "Destino $dst ja contem arquivos."
  fi
  [[ "$opt" == nocow ]] && run chattr +C "$dst"
  if [[ "$opt" == nocow-avd && -d "$src" ]]; then
    for d in "$src"/avd*/; do
      [[ -d "$d" ]] || continue
      user_dir "$dst/$(basename "$d")"
      run chattr +C "$dst/$(basename "$d")"
    done
  fi
  return 0
}

retire_original() { # move o original para ~/.pre-ssd2 (mesmo disco => instantaneo)
  local src="$1" rel="${1#"$USER_HOME"/}"
  [[ ! -e "$PRE/$rel" ]] || die "$PRE/$rel ja existe."
  user_dir "$PRE/$(dirname "$rel")"
  run chmod 700 "$PRE"
  run mv "$src" "$PRE/$rel"
  echo "  original preservado em $PRE/$rel"
}

is_done() { # ja montado do Workspace ou symlink para ele
  [[ -L "$1" && "$(readlink "$1")" == "$WS"/* ]] && return 0
  mountpoint -q "$1" 2>/dev/null && [[ "$(findmnt -rno LABEL "$1" 2>/dev/null)" == "$LABEL" ]] && return 0
  return 1
}

# ----------------------------------------------------------------------------- itens
setup_bind() { # rel_home ; rel_ws ; cow
  local src="$USER_HOME/$1" dst="$WS/$2" cow="${3:-}" req
  req="$(mount_root_for "$2")"
  is_done "$src" && { echo "  ja configurado: $src"; return; }
  echo "-- bind: $src <- $dst"
  prepare_dest "$dst" "$cow" "$src"
  if [[ -d "$src" && ! -L "$src" && -n "$(ls -A "$src" 2>/dev/null)" ]]; then
    mountpoint -q "$src" && die "$src ja e ponto de montagem de outro disco."
    busy_check "$src"
    copy_verify "$src" "$dst"
    retire_original "$src"
  fi
  user_dir "$src" # pasta vazia existente e reaproveitada
  run chattr +i "$src"
  fstab_has "$src" || fstab_add "$dst  $src  none  bind,nofail,$HIDE,x-systemd.requires-mounts-for=$req  0 0"
  run mount "$src"
}

setup_symlink() { # rel_home ; rel_ws
  local src="$USER_HOME/$1" dst="$WS/$2"
  is_done "$src" && { echo "  ja configurado: $src"; return; }
  echo "-- symlink: $src -> $dst"
  prepare_dest "$dst"
  if [[ -d "$src" && ! -L "$src" ]]; then
    if [[ -n "$(ls -A "$src" 2>/dev/null)" ]]; then
      busy_check "$src"
      copy_verify "$src" "$dst"
      retire_original "$src"
    else
      run rmdir "$src"
    fi
  fi
  user_dir "$(dirname "$src")"
  if $DRY_RUN; then echo "  [dry-run] ln -s $dst $src"; else as_user ln -s "$dst" "$src"; fi
}

setup_system_mount() { # caminho ; subvolume ; dispositivo
  local mp="$1" sv="$2" part="$3" tmp
  if [[ "$(findmnt -rno LABEL "$mp" 2>/dev/null)" == "$LABEL" ]]; then echo "  ja configurado: $mp"; return; fi
  echo "-- montagem de sistema: $mp <- $sv"
  tmp="/mnt/workspace-$sv"
  run mkdir -p "$tmp"
  run mount -o "$OPTS,subvol=/$sv" "$part" "$tmp"
  if [[ -d "$mp" ]] && [[ -n "$(ls -A "$mp" 2>/dev/null)" ]]; then
    copy_verify "$mp" "$tmp"
    run chmod --reference="$mp" "$tmp"
  fi
  run umount "$tmp"; run rmdir "$tmp"
  if mountpoint -q "$mp"; then # ex.: @docker do disco do sistema (03_btrfs.sh)
    fstab_comment_mountpoint "$mp"
    run umount "$mp"
  elif [[ -n "$(ls -A "$mp" 2>/dev/null)" ]]; then
    run mv "$mp" "$mp.pre-ssd2"
    echo "  original preservado em $mp.pre-ssd2"
  fi
  if ! $DRY_RUN; then
    mkdir -p "$mp"
    [[ -z "$(ls -A "$mp")" ]] || die "$mp nao ficou vazio."
  fi
  run chattr +i "$mp"
  fstab_has "$mp" || fstab_add "LABEL=$LABEL  $mp  btrfs  $OPTS,subvol=/$sv,$EXTRA  0 0"
  run mount "$mp"
}

# ============================================================================= fluxo
step "SSD secundario (Workspace)"
$DRY_RUN && echo "MODO DRY-RUN: nada sera alterado."

if $DRY_RUN && [[ -n "$FORCE_DEVICE" ]]; then
  echo "Simulacao em $FORCE_DEVICE: ignorando configuracao existente (itens ja feitos aparecem como 'ja configurado')."
elif already_configured; then
  echo "Workspace ja configurado neste sistema. Pulando."
  exit 0
fi

if [[ -n "$FORCE_DEVICE" ]]; then
  [[ -b "$FORCE_DEVICE" ]] || die "$FORCE_DEVICE nao e um disco."
  if disk_is_empty "$FORCE_DEVICE"; then CANDIDATES=("$FORCE_DEVICE")
  elif $DRY_RUN; then echo "Aviso: $FORCE_DEVICE NAO esta vazio (aceito apenas no dry-run)."; CANDIDATES=("$FORCE_DEVICE")
  else die "$FORCE_DEVICE nao esta vazio."; fi
else
  mapfile -t CANDIDATES < <(find_candidates)
fi

if [[ ${#CANDIDATES[@]} -eq 0 ]]; then
  echo "Nenhum segundo SSD vazio encontrado. Pulando."
  exit 0
fi
if [[ ! -r /dev/tty ]]; then
  echo "Sem terminal interativo para confirmar. Pulando."
  exit 0
fi

if $DRY_RUN; then echo "[SIMULACAO] Disco(s) considerado(s):"; else echo "SSD(s) vazio(s) encontrado(s):"; fi
for i in "${!CANDIDATES[@]}"; do echo "  $((i + 1))) ${CANDIDATES[$i]}  $(describe "${CANDIDATES[$i]}")"; done
echo
echo "Ele pode virar o \"$LABEL\": um Btrfs separado do sistema com projetos, documentos,"
echo "SDKs, emuladores, caches, jogos e dados do Docker, nos mesmos caminhos de sempre."
read -r -p "Configurar o SSD como $LABEL? [s/N] " ans </dev/tty
[[ "$ans" =~ ^[sS]$ ]] || { echo "Pulando."; exit 0; }

DEV="${CANDIDATES[0]}"
if [[ ${#CANDIDATES[@]} -gt 1 ]]; then
  read -r -p "Numero do disco: " n </dev/tty
  [[ "$n" =~ ^[0-9]+$ && "$n" -ge 1 && "$n" -le ${#CANDIDATES[@]} ]] || die "Opcao invalida."
  DEV="${CANDIDATES[$((n - 1))]}"
fi
SERIAL="$(lsblk -dno SERIAL "$DEV" | xargs)"; SERIAL="${SERIAL:-$(basename "$DEV")}"
echo
if $DRY_RUN; then
  echo "[SIMULACAO] Na execucao real, $DEV ($(describe "$DEV")) seria APAGADO. Agora nada sera alterado."
else
  echo "!!! $DEV ($(describe "$DEV")) sera APAGADO DEFINITIVAMENTE. !!!"
fi
read -r -p "Para confirmar digite: FORMATAR $SERIAL > " ans </dev/tty
[[ "$ans" == "FORMATAR $SERIAL" ]] || { echo "Confirmacao nao recebida. Nada foi alterado."; exit 0; }

command -v rsync &>/dev/null || run pacman -S --needed --noconfirm rsync

step "Particionando e formatando $DEV"
run wipefs --all "$DEV"
if $DRY_RUN; then
  echo "  [dry-run] sfdisk: GPT + 1 particao Linux (disco inteiro)"
  echo "  [dry-run] mkfs.btrfs -L $LABEL -d single -m dup <particao>"
  PART="${DEV}1"
else
  printf 'label: gpt\nstart=2048, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="%s"\n' "$LABEL" |
    sfdisk --wipe always --wipe-partitions always "$DEV"
  partprobe "$DEV" || true
  udevadm settle
  PART="$(lsblk -nrpo NAME "$DEV" | sed -n 2p)"
  [[ -b "$PART" ]] || die "Particao nao encontrada."
  mkfs.btrfs -L "$LABEL" -d single -m dup "$PART"
  udevadm settle
fi

step "Subvolumes"
TOP="/mnt/workspace-top"
run mkdir -p "$TOP"
run mount -o "subvolid=5,$OPTS" "$PART" "$TOP"
for e in "${SUBVOL_MOUNTS[@]}" "${SYSTEM_MOUNTS[@]}"; do
  sv="${e#*|}"; [[ "$sv" == @* ]] || sv="${e%%|*}"
  run btrfs subvolume create "$TOP/$sv"
done
run umount "$TOP"; run rmdir "$TOP"

step "Montando o Workspace"
user_dir "$WS"
run chattr +i "$WS"
run mount -o "$OPTS,subvol=/@workspace" "$PART" "$WS"
run chown "$TARGET_USER:$TARGET_USER" "$WS" # raiz do Btrfs novo pertence ao root
for e in "${SUBVOL_MOUNTS[@]}"; do
  mp="${e#*|}"; [[ "$mp" == . ]] && continue
  user_dir "$WS/$mp"
  run chattr +i "$WS/$mp"
done
run cp -a /etc/fstab "/etc/fstab.pre-workspace-$STAMP"
$DRY_RUN || echo "Backup: /etc/fstab.pre-workspace-$STAMP"
lines=("" "# --- SSD secundario \"$LABEL\" ($(describe "$DEV")) — Btrfs independente do sistema ---")
for e in "${SUBVOL_MOUNTS[@]}"; do
  sv="${e%%|*}"; mp="${e#*|}"
  if [[ "$mp" == . ]]; then lines+=("LABEL=$LABEL  $WS  btrfs  $OPTS,subvol=/$sv,$EXTRA  0 0")
  else lines+=("LABEL=$LABEL  $WS/$mp  btrfs  $OPTS,subvol=/$sv,$EXTRA,$HIDE  0 0"); fi
done
fstab_add "${lines[@]}"
run umount "$WS"
run mount "$WS"
for e in "${SUBVOL_MOUNTS[@]}"; do mp="${e#*|}"; [[ "$mp" == . ]] || run mount "$WS/$mp"; done
for e in "${SUBVOL_MOUNTS[@]}"; do mp="${e#*|}"; run chown "$TARGET_USER:$TARGET_USER" "$WS/${mp#.}"; done

step "Pastas do usuario (bind mounts)"
for e in "${BINDS[@]}"; do IFS='|' read -r a b c <<<"$e"; setup_bind "$a" "$b" "$c"; done

step "Dados de ferramentas (symlinks)"
for e in "${SYMLINKS[@]}"; do IFS='|' read -r a b <<<"$e"; setup_symlink "$a" "$b"; done

step "Docker e containerd"
DOCKER_WAS_ACTIVE=false
systemctl is-active --quiet docker.socket 2>/dev/null && DOCKER_WAS_ACTIVE=true
run systemctl stop docker.socket docker.service containerd.service 2>/dev/null || true
for e in "${SYSTEM_MOUNTS[@]}"; do IFS='|' read -r a b <<<"$e"; setup_system_mount "$a" "$b" "$PART"; done
for svc in docker containerd; do
  run mkdir -p "/etc/systemd/system/$svc.service.d"
  if $DRY_RUN; then echo "  [dry-run] drop-in $svc.service: RequiresMountsFor=/var/lib/docker /var/lib/containerd"
  else printf '# Dados no SSD Workspace: sem ele montado, o servico nao inicia.\n[Unit]\nRequiresMountsFor=/var/lib/docker /var/lib/containerd\n' \
    >"/etc/systemd/system/$svc.service.d/workspace-ssd.conf"; fi
done
run systemctl daemon-reload
$DRY_RUN || ! $DOCKER_WAS_ACTIVE || systemctl start docker.socket

step "Snapshots, TRIM e verificacao de integridade"
if command -v snapper &>/dev/null; then
  snapper list-configs 2>/dev/null | grep -qw workspace || run snapper -c workspace create-config "$WS"
  run snapper -c workspace set-config TIMELINE_CREATE=yes ALLOW_USERS="$TARGET_USER" SYNC_ACL=yes
  snapper list-configs 2>/dev/null | grep -qw development || run snapper -c development create-config "$WS/Development"
  run snapper -c development set-config TIMELINE_CREATE=no ALLOW_USERS="$TARGET_USER" SYNC_ACL=yes
  echo "Limites de retencao: aplicados pelo 05_snapshots.sh."
else
  echo "Snapper nao instalado: snapshots do Workspace nao configurados."
fi
run systemctl enable --now fstrim.timer
run systemctl enable --now "btrfs-scrub@$(systemd-escape -p "$WS").timer"

step "Resumo"
$DRY_RUN || findmnt -R -o TARGET,SOURCE "$WS"
$DRY_RUN || btrfs filesystem show "$PART"
echo
echo "Workspace configurado. Originais de pastas que ja tinham dados (se houver): $PRE"
echo "Depois de validar o uso, eles podem ser apagados com: rm -rf $PRE"
