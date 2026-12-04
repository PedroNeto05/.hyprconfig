#!/usr/bin/env bash
#
# Widget de privacidade para a waybar (custom/privacy): corta o acesso de
# todos os programas a webcam e/ou aos microfones, cada um separado.
#
#   status                     -> JSON com o estado real da camera e do microfone
#   camera|mic|all block       -> bloqueia
#   camera|mic|all unblock     -> libera
#
# O clique abre um menu GTK (menus/privacy.xml, mesmo visual do menu de modo
# de energia) com bloquear/liberar para cada um e para os dois.
#
# Camera: /usr/local/bin/camera-privacy (root, sem senha via
# /etc/sudoers.d/camera-privacy) tira o driver da webcam do kernel. Ver o
# comentario do helper.
#
# Microfone: muta TODAS as fontes de audio do PipeWire (menos os .monitor, que
# sao a saida do som). Enquanto o bloqueio estiver ligado, cada "status" muta
# de novo qualquer fonte que apareceu ou foi desmutada (um headset bluetooth
# conectado depois, um app que mexeu no mute). Ao liberar, so desmuta as
# fontes que estavam ligadas antes do bloqueio.

set -u

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/waybar"
# Existe = microfone bloqueado. Conteudo: fontes que ja estavam mutadas antes.
MIC_STATE="$STATE_DIR/privacy-mic"
HELPER=/usr/local/bin/camera-privacy
SIGNAL=9
RED="#f7768e"

json() { printf '{"text":"%s","class":"%s","tooltip":"%s"}\n' "$1" "$2" "$3"; }

# Fontes reais (sem monitores), uma por linha: "<nome> <yes|no>" (mutada?).
sources() {
  pactl list sources 2>/dev/null | awk '
    /^[[:space:]]*Name: / { name = $2 }
    /^[[:space:]]*Mute: / { if (name !~ /\.monitor$/) print name, $2 }'
}

mute_all() {
  sources | while read -r name muted; do
    [ "$muted" = yes ] || pactl set-source-mute "$name" 1
  done
}

camera_blocked() { [ -x "$HELPER" ] && [ "$("$HELPER" status)" = blocked ]; }
mic_blocked() { [ -e "$MIC_STATE" ]; }

camera() {
  if [ ! -x "$HELPER" ]; then
    notify-send -u critical "Privacidade" \
      "Bloqueio da camera nao instalado.\nRode: bash ~/.hyprconfig/modules/post/06_privacy.sh"
    return 1
  fi
  if [ "$1" = block ]; then camera_blocked && return 0; else camera_blocked || return 0; fi
  local OUT
  OUT=$(sudo -n "$HELPER" "$1" 2>&1) ||
    notify-send -u critical "Privacidade" "Falha no camera-privacy $1:\n$OUT"
}

mic() {
  if [ "$1" = block ]; then
    if ! mic_blocked; then
      mkdir -p "$STATE_DIR"
      sources | awk '$2 == "yes" { print $1 }' >"$MIC_STATE"
    fi
    mute_all
  elif mic_blocked; then
    sources | while read -r name _; do
      grep -qxF "$name" "$MIC_STATE" || pactl set-source-mute "$name" 0
    done
    rm -f "$MIC_STATE"
  fi
}

case "${1:-status}" in
camera | mic | all)
  case "${2:-}" in
  block | unblock) ;;
  *)
    echo "Uso: $0 {camera|mic|all} {block|unblock}" >&2
    exit 1
    ;;
  esac
  [ "$1" = all ] || [ "$1" = mic ] && mic "$2"
  [ "$1" = all ] || [ "$1" = camera ] && camera "$2"
  pkill -RTMIN+"$SIGNAL" -x waybar
  ;;
status)
  mic_blocked && mute_all # reaplica o bloqueio em fontes novas
  # Cada icone fica vermelho sozinho quando o seu bloqueio esta ligado.
  if camera_blocked; then
    CAM="<span color='$RED'>󰗟</span>"; CAM_TXT="bloqueada"
  else
    CAM="󰄀"; CAM_TXT="liberada"
  fi
  [ ! -x "$HELPER" ] && CAM_TXT="bloqueio nao instalado (rode modules/post/06_privacy.sh)"
  if mic_blocked; then
    MIC="<span color='$RED'>󰍭</span>"; MIC_TXT="bloqueado"
  else
    MIC="󰍬"; MIC_TXT="liberado"
  fi

  if camera_blocked && mic_blocked; then
    CLASS=blocked
  elif camera_blocked || mic_blocked; then
    CLASS=partial
  else
    CLASS=free
  fi
  json "$CAM $MIC" "$CLASS" "Câmera: ${CAM_TXT}\\nMicrofone: ${MIC_TXT}\\nClique para escolher o que bloquear"
  ;;
*)
  echo "Uso: $0 {status|camera|mic|all} [block|unblock]" >&2
  exit 1
  ;;
esac
