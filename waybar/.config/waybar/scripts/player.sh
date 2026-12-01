#!/bin/bash
#
# Widget de midia para a waybar (custom/player).
#
# Fica rodando com "playerctl --follow" e so imprime quando o status ou a
# musica mudam (antes era polling de 3 playerctl por segundo). Sem player
# tocando/pausado imprime texto vazio e o modulo some.

MAX=40

# Escapa para JSON (\ e ") e depois para o markup Pango (& < >).
escape() {
  local s=$1
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  # O "&" e escapado na substituicao: no bash 5.2+ um "&" cru ali vira o
  # texto encontrado (patsub_replacement), e "<" sairia como "<lt;".
  s=${s//&/\&amp;}
  s=${s//</\&lt;}
  s=${s//>/\&gt;}
  printf '%s' "$s"
}

emit() {
  local status=$1 artist=$2 title=$3 class icon text full

  case "$status" in
  Playing) class="playing" icon="󰐊" ;;
  Paused) class="paused" icon="󰏤" ;;
  *)
    echo '{"text": ""}'
    return
    ;;
  esac

  if [ -n "$artist" ] && [ -n "$title" ]; then
    full="$artist - $title"
  else
    full="${title:-${artist:-...}}"
  fi

  text=$full
  [ ${#text} -gt $MAX ] && text="${text:0:$MAX}..."

  echo "{\"text\": \"$icon $(escape "$text")\", \"tooltip\": \"$(escape "$full")\", \"class\": \"$class\"}"
}

# Estado inicial (o --follow so imprime na primeira mudanca).
emit "$(playerctl status 2>/dev/null)" \
  "$(playerctl metadata artist 2>/dev/null)" \
  "$(playerctl metadata title 2>/dev/null)"

# Sem pipe ("| while" criaria um subshell que a waybar nao mata no reload e
# ficaria orfao junto com o playerctl): o loop roda neste processo e o trap
# encerra o playerctl quando a waybar mata o script.
exec 3< <(playerctl --follow metadata --format $'{{status}}\t{{artist}}\t{{title}}' 2>/dev/null)
PCTL_PID=$!
trap 'kill "$PCTL_PID" 2>/dev/null; exit 0' TERM INT HUP
trap 'kill "$PCTL_PID" 2>/dev/null' EXIT

while IFS=$'\t' read -r -u 3 status artist title; do
  emit "$status" "$artist" "$title"
done
