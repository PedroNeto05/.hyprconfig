#!/bin/bash
#
# Widget de brilho para a waybar (custom/backlight).
#
#   (sem argumento) -> fica rodando e imprime JSON sempre que o brilho muda
#   up / down       -> ajusta o brilho em 5% (scroll no modulo)
#
# Substitui o modulo "backlight" nativo, que no desktop (sem nada em
# /sys/class/backlight) aparecia como "0%". Sem dispositivo o script imprime
# texto vazio e o modulo some da barra.

set -u

case "${1:-}" in
up) exec brightnessctl -q set 5%+ ;;
down) exec brightnessctl -q set 5%- ;;
esac

DEV=$(ls -d /sys/class/backlight/* 2>/dev/null | head -1)
if [ -z "$DEV" ]; then
  echo '{"text": ""}'
  # Fica parado em vez de sair: se o script terminasse, a waybar
  # o reexecutaria em loop.
  exec sleep infinity
fi

ICONS=("󰃞" "󰃟" "󰃠")
read -r MAX <"$DEV/max_brightness"
LAST=""

# Polling barato: so builtins do bash (read) e um sleep a cada meio segundo.
while :; do
  read -r CUR <"$DEV/brightness"
  if [ "$CUR" != "$LAST" ]; then
    LAST=$CUR
    PCT=$((CUR * 100 / MAX))
    IDX=$((PCT * (${#ICONS[@]} - 1) / 100))
    echo "{\"text\": \"${ICONS[$IDX]} <span font_size='10pt'>${PCT}%</span>\", \"tooltip\": \"Brilho: ${PCT}%\"}"
  fi
  sleep 0.5
done
