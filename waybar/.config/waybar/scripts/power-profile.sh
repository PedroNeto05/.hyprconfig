#!/bin/bash
#
# Widget de modo de energia para a waybar (custom/power-profile).
#
#   status       -> imprime JSON para o modulo
#   set <modo>   -> aplica eco|balanced|performance|turbo (itens do menu,
#                   menus/power-mode.xml) e notifica
#   next / prev  -> troca para o proximo/anterior modo (SUPER+SHIFT+P, scroll)
#
# Quem faz o trabalho e o /usr/local/bin/power-mode (modules/post/laptop/),
# instalado so em notebook: usa o platform_profile do firmware + EPP da CPU e
# oferece Economico / Equilibrado / Desempenho / Turbo conforme o hardware.
# A escrita precisa de root, liberada sem senha em /etc/sudoers.d/power-mode.
#
# O modulo so aparece em notebook (bateria presente) com o power-mode
# instalado e algum modo disponivel; nos demais casos o texto sai vazio e a
# waybar esconde o modulo.

set -u

PM=/usr/local/bin/power-mode

hidden() {
  [ "${1:-status}" = "status" ] && echo '{"text": ""}'
  exit 0
}

ls -d /sys/class/power_supply/BAT* >/dev/null 2>&1 || hidden "${1:-status}"
[ -x "$PM" ] || hidden "${1:-status}"
[ -n "$("$PM" list 2>/dev/null)" ] || hidden "${1:-status}"

icon_for() {
  case "$1" in
  eco) echo "󰌪" ;;
  balanced) echo "󰾅" ;;
  performance) echo "󰓅" ;;
  turbo) echo "󱐋" ;;
  *) echo "󰈐" ;;
  esac
}

label_for() {
  case "$1" in
  eco) echo "Econômico" ;;
  balanced) echo "Equilibrado" ;;
  performance) echo "Desempenho" ;;
  turbo) echo "Turbo" ;;
  *) echo "$1" ;;
  esac
}

case "${1:-status}" in
status)
  CUR=$("$PM" get)
  LIST=$("$PM" list | while read -r m; do
    if [ "$m" = "$CUR" ]; then printf '\\n  ● %s' "$(label_for "$m")"; else printf '\\n     %s' "$(label_for "$m")"; fi
  done)
  printf '{"text": "%s", "tooltip": "Modo de energia%s\\n\\nClique: escolher · Rolar: alternar", "class": "%s"}\n' \
    "$(icon_for "$CUR")" "$LIST" "$CUR"
  ;;
next | prev | set)
  ARGS=("$1")
  if [ "$1" = set ]; then
    case "${2:-}" in
    eco | balanced | performance | turbo) ;;
    *) echo "Uso: $0 set {eco|balanced|performance|turbo}" >&2; exit 1 ;;
    esac
    if ! "$PM" list | grep -qx "$2"; then
      notify-send -a "Energia" -i battery -t 3000 -h string:x-dunst-stack-tag:power-mode \
        "Modo de energia" "$(label_for "$2") não existe neste notebook." 2>/dev/null
      exit 2
    fi
    ARGS+=("$2")
  fi
  if ! OUT=$(sudo -n "$PM" "${ARGS[@]}" 2>&1); then
    notify-send -a "Energia" -u normal -i battery -h string:x-dunst-stack-tag:power-mode \
      "Modo de energia" "Não foi possível trocar: ${OUT##*: }" 2>/dev/null
    exit 1
  fi
  [ "$1" = set ] && OUT="$2"
  notify-send -a "Energia" -i battery -t 2000 -h string:x-dunst-stack-tag:power-mode \
    "Modo de energia" "$(label_for "$OUT")" 2>/dev/null
  # Atualiza o modulo na hora (o intervalo dele e de alguns segundos).
  pkill -RTMIN+8 waybar 2>/dev/null
  ;;
*)
  echo "Uso: $0 {status|set <modo>|next|prev}" >&2
  exit 1
  ;;
esac
