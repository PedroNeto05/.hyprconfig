#!/bin/bash
#
# Configuracao inicial do DankMaterialShell (DMS).
#
# O DMS guarda preferencias em ~/.config/DankMaterialShell/settings.json e estado
# (wallpaper, modo noturno) em ~/.local/state/DankMaterialShell/session.json. A
# interface grava nesses arquivos, entao eles NAO sao linkados pelo stow: um
# symlink faria cada ajuste pela GUI aparecer como mudanca no git. Em vez disso,
# este modulo copia valores iniciais so quando o arquivo ainda nao existe.
#
# O plugin toggleHosts e linkado pelo stow (pacote `dms`), porque o DMS so le
# os arquivos dele, nunca escreve.

configure_dms() {
  if ! command -v dms &>/dev/null; then
    echo "Aviso: dms nao encontrado. Pulando configuracao do DankMaterialShell."
    return
  fi

  local DMS_CONFIG_DIR="$HOME/.config/DankMaterialShell"
  local DMS_STATE_DIR="$HOME/.local/state/DankMaterialShell"
  local ASSETS_DIR="$SCRIPT_DIR/modules/post/assets"

  mkdir -p "$DMS_CONFIG_DIR" "$DMS_STATE_DIR"

  echo "Configurando preferencias iniciais do DankMaterialShell..."
  if [ -s "$DMS_CONFIG_DIR/settings.json" ]; then
    echo "settings.json ja existe. Mantendo as preferencias atuais."
  else
    cp "$ASSETS_DIR/dms-settings.json" "$DMS_CONFIG_DIR/settings.json"
    echo "settings.json inicial copiado (idle por bateria/tomada, avisos de bateria)."
  fi

  if [ -s "$DMS_STATE_DIR/session.json" ]; then
    echo "session.json ja existe. Mantendo wallpaper atual."
  else
    printf '{\n    "wallpaperPath": "%s"\n}\n' "$DOTFILES_DIR/wallpapers/cyberpunk.jpg" \
      >"$DMS_STATE_DIR/session.json"
    echo "Wallpaper inicial definido: $DOTFILES_DIR/wallpapers/cyberpunk.jpg"
  fi

  # Maquinas instaladas antes da migracao tinham o battery-notify.service; o DMS
  # agora faz esses avisos e manter os dois duplicaria as notificacoes.
  if systemctl --user is-enabled battery-notify.service &>/dev/null; then
    echo "Desativando battery-notify.service (substituido pelos avisos do DMS)..."
    systemctl --user disable --now battery-notify.service || true
  fi
}
