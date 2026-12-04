#!/usr/bin/env bash
#
# Acoes do menu do limite de carga, aberto pelo clique no modulo "battery" da
# waybar (menus/battery-limit.xml).
#
#   on      -> limita a carga a 80%
#   off     -> carrega ate 100%
#   status  -> mostra o estado atual numa notificacao
#
# O menu e fixo (a waybar le o arquivo uma vez), entao o estado aparece na
# notificacao. Quem mexe no firmware e /usr/local/bin/battery-limit (root, sem
# senha via /etc/sudoers.d/battery-limit). Ver o comentario do helper.

set -u

HELPER=/usr/local/bin/battery-limit

notify_status() {
  case "$("$HELPER" status)" in
  on) notify-send "Bateria" "Carga limitada a 80%" ;;
  off) notify-send "Bateria" "Carregando até 100%" ;;
  *) notify-send -u critical "Bateria" "Este notebook não expõe limite de carga" ;;
  esac
}

if [ ! -x "$HELPER" ]; then
  notify-send -u critical "Bateria" \
    "Limite de carga não instalado.\nRode: bash ~/.hyprconfig/modules/post/07_battery.sh"
  exit 1
fi

case "${1:-status}" in
on | off)
  if OUT=$(sudo -n "$HELPER" "$1" 2>&1); then
    notify_status
  else
    notify-send -u critical "Bateria" "Falha no battery-limit $1:\n$OUT"
  fi
  ;;
status) notify_status ;;
*)
  echo "Uso: $0 {on|off|status}" >&2
  exit 1
  ;;
esac
