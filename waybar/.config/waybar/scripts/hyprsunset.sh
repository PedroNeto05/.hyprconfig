#!/usr/bin/env bash
#
# Widget de night shift para a waybar (custom/hyprsunset).
#
#   status -> imprime JSON com o estado REAL do filtro
#   toggle -> liga/desliga o filtro sem matar o daemon
#
# O hyprsunset roda o dia todo (autostart) aplicando os perfis de
# ~/.config/hypr/hyprsunset.conf. Por isso "processo rodando" nao significa
# "filtro ligado": das 11h as 15h o perfil e identity (sem filtro).
#
# O estado vem de "hyprctl hyprsunset profile" (so consulta, nao reaplica).
# O clique grava um override manual que vale ate a proxima troca de perfil:
# quando o horario muda, o proprio hyprsunset aplica o novo perfil e o
# override e descartado. O "identity" nao aparece em "hyprctl hyprsunset
# temperature", entao o override precisa ficar num arquivo de estado.

set -u

STATE_FILE="${XDG_RUNTIME_DIR:-/tmp}/waybar-hyprsunset.state"
# Temperatura usada ao ligar manualmente num horario em que o agendamento
# esta desligado (mesma do perfil das 15h).
MANUAL_TEMP=2500
# Ate esta temperatura o icone/cor passa a ser de "noite".
NIGHT_MAX=2200

PID=$(pgrep -x hyprsunset | head -1)

json() { printf '{"text":"%s","class":"%s","tooltip":"%s"}\n' "$1" "$2" "$3"; }

# --- daemon parado ---------------------------------------------------------
if [ -z "$PID" ]; then
  rm -f "$STATE_FILE"
  case "${1:-status}" in
  toggle) setsid -f hyprsunset >/dev/null 2>&1 ;;
  *) json "󰖨" "stopped" "Night shift: hyprsunset parado\\nClique para iniciar" ;;
  esac
  exit 0
fi

# --- perfil agendado ativo -------------------------------------------------
PROFILE=$(hyprctl hyprsunset profile 2>/dev/null)
P_TIME=$(sed -n 's/^Time: *//p' <<<"$PROFILE")
P_TEMP=$(sed -n 's/^Temperature: *//p' <<<"$PROFILE")

if grep -qiE '^Identity: *(true|1)' <<<"$PROFILE"; then
  SCHED=0
elif [[ "$P_TEMP" =~ ^[0-9]+$ ]]; then
  # 6000K+ e luz do dia: na pratica, sem filtro.
  [ "$P_TEMP" -lt 6000 ] && SCHED=$P_TEMP || SCHED=0
else
  # Sem perfis configurados: usa a temperatura corrente.
  T=$(hyprctl hyprsunset temperature 2>/dev/null)
  [[ "$T" =~ ^[0-9]+$ ]] && [ "$T" -lt 6000 ] && SCHED=$T || SCHED=0
fi

# --- override manual (so vale para o mesmo daemon e o mesmo perfil) --------
EFFECTIVE=$SCHED
MANUAL=0
if [ -r "$STATE_FILE" ]; then
  read -r S_PID S_TIME S_TEMP <"$STATE_FILE"
  if [ "${S_PID:-}" = "$PID" ] && [ "${S_TIME:-}" = "$P_TIME" ]; then
    EFFECTIVE=$S_TEMP
    MANUAL=1
  else
    rm -f "$STATE_FILE"
  fi
fi

case "${1:-status}" in
toggle)
  if [ "$EFFECTIVE" -gt 0 ]; then
    NEW=0
    hyprctl hyprsunset identity >/dev/null
  else
    [ "$SCHED" -gt 0 ] && NEW=$SCHED || NEW=$MANUAL_TEMP
    hyprctl hyprsunset temperature "$NEW" >/dev/null
  fi
  # Voltou a coincidir com o agendamento: nao ha override.
  if [ "$NEW" = "$SCHED" ]; then
    rm -f "$STATE_FILE"
  else
    echo "$PID $P_TIME $NEW" >"$STATE_FILE"
  fi
  ;;
status)
  if [ "$SCHED" -gt 0 ]; then SCHED_TXT="${SCHED}K"; else SCHED_TXT="desligado"; fi
  EXTRA="Agendado (desde ${P_TIME:-?}): ${SCHED_TXT}"
  [ "$MANUAL" = 1 ] && EXTRA="${EXTRA}\\nManual ate a proxima troca de perfil"

  if [ "$EFFECTIVE" -eq 0 ]; then
    json "󰖨" "off" "Night shift: desligado\\n${EXTRA}"
  elif [ "$EFFECTIVE" -le "$NIGHT_MAX" ]; then
    json "󰖔" "night" "Night shift: ${EFFECTIVE}K\\n${EXTRA}"
  else
    json "󰖚" "warm" "Night shift: ${EFFECTIVE}K\\n${EXTRA}"
  fi
  ;;
*)
  echo "Uso: $0 {status|toggle}" >&2
  exit 1
  ;;
esac
