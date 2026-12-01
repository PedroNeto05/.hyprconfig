#!/bin/bash
# Apaga do historico do cliphist (Super+C) as imagens copiadas ha mais de DIAS.
# Textos nao expiram: ficam ate o limite de -max-items (ver autostart.lua).
# Mexe so no banco do clipboard, nunca nos arquivos de ~/Pictures/screenshots.
#
# O cliphist nao guarda data de cada item, entao este script mantem um arquivo
# de estado "id epoch" com o momento em que cada imagem foi vista pela primeira
# vez. Roda periodicamente via cliphist-expire.timer; uma imagem nova recebe o
# horario da primeira execucao que a encontra (erro maximo = intervalo do timer).

DIAS=7
ESTADO="${XDG_CACHE_HOME:-$HOME/.cache}/cliphist/imagens-vistas"

command -v cliphist >/dev/null 2>&1 || exit 1

agora=$(date +%s)
limite=$((agora - DIAS * 86400))

declare -A visto
if [ -f "$ESTADO" ]; then
  while read -r id ts; do
    [[ "$id" =~ ^[0-9]+$ && "$ts" =~ ^[0-9]+$ ]] && visto[$id]=$ts
  done <"$ESTADO"
fi

expiradas=""
novo_estado=""

# Linha do cliphist list: "<id>\t[[ binary data 123 KiB png 1920x1080 ]]"
while IFS= read -r linha; do
  id=${linha%%$'\t'*}
  ts=${visto[$id]:-$agora}

  if ((ts < limite)); then
    expiradas+="$linha"$'\n'
  else
    novo_estado+="$id $ts"$'\n'
  fi
done < <(cliphist list | awk -F'\t' '$2 ~ /^\[\[ binary data/')

if [ -n "$expiradas" ]; then
  printf '%s' "$expiradas" | cliphist delete
fi

mkdir -p "$(dirname "$ESTADO")"
printf '%s' "$novo_estado" >"$ESTADO.tmp" && mv "$ESTADO.tmp" "$ESTADO"
