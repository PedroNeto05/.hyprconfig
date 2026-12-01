#!/bin/bash

setup_pre_environment() {
  echo "Preparando pastas base do sistema para evitar conflitos com o Stow..."
  mkdir -p "$HOME/.config" "$HOME/.local/share" "$HOME/.local/bin"

  echo "Aplicando dotfiles com Stow (Modular)..."

  local PACKAGES=(hypr rofi waybar keyboard themes git vesktop dunst nautilus-scripts systemd-daemons scripts swappy zathura voxtype wireplumber)

  for pkg in "${PACKAGES[@]}"; do
    if [ -d "$DOTFILES_DIR/$pkg" ]; then
      echo "Linkando: $pkg"
      stow -d "$DOTFILES_DIR" -R "$pkg" -t "$HOME"
    else
      echo "Aviso: Pacote $pkg nao encontrado em $DOTFILES_DIR"
    fi
  done

  echo "Instalando fontes do Rofi..."
  mkdir -p "$HOME/.local/share/fonts"

  local IFONTES="$DOTFILES_DIR/rofi/.config/rofi/fonts"
  if [ -d "$IFONTES" ]; then
    cp -rf "$IFONTES/"* "$HOME/.local/share/fonts/"
    echo "Fontes copiadas para $HOME/.local/share/fonts"
  fi

  fc-cache -fv >/dev/null

  echo "Clonando repositorio de dotfiles na home..."
  local CLONE_DIR="$HOME/.dotfiles"

  if [ -d "$CLONE_DIR" ]; then
    echo "Diretorio ~/.dotfiles ja existe. Pulando clone..."
  else
    git clone https://github.com/PedroNeto05/.dotfiles.git "$CLONE_DIR"
  fi

  echo "Executando stow.sh a partir do repositorio..."
  if [ -f "$CLONE_DIR/stow.sh" ]; then
    bash "$CLONE_DIR/stow.sh"
  else
    echo "Aviso: stow.sh nao encontrado em $CLONE_DIR"
  fi

  local BTRFS_SCRIPT="$SCRIPT_DIR/modules/pre/03_btrfs.sh"

  if command -v snapper &>/dev/null; then
    echo "Snapper detectado no sistema."
    if [ -f "$BTRFS_SCRIPT" ]; then
      echo "Executando $BTRFS_SCRIPT..."
      sudo bash "$BTRFS_SCRIPT"
    else
      echo "$BTRFS_SCRIPT nao encontrado."
    fi
  else
    echo "Snapper nao instalado. Pulando configuracao BTRFS."
  fi

  # SSD secundario opcional: so age se houver um segundo SSD vazio (e pergunta antes)
  local WORKSPACE_SCRIPT="$SCRIPT_DIR/modules/pre/04_workspace_ssd.sh"
  if [ -f "$WORKSPACE_SCRIPT" ]; then
    sudo bash "$WORKSPACE_SCRIPT" --user "$USER"
  fi

  local SNAPSHOTS_SCRIPT="$SCRIPT_DIR/modules/pre/05_snapshots.sh"
  if command -v snapper &>/dev/null && [ -f "$SNAPSHOTS_SCRIPT" ]; then
    echo "Aplicando politica de snapshots..."
    sudo bash "$SNAPSHOTS_SCRIPT" --user "$USER"
  fi

  echo "Instalando TPM (Tmux Plugin Manager)..."
  local TPM_DIR="$HOME/.tmux/plugins/tpm"

  if [ -d "$TPM_DIR" ]; then
    echo "TPM ja esta instalado. Pulando clone..."
  else
    git clone https://github.com/tmux-plugins/tpm "$TPM_DIR"
  fi

  echo "Pre-install concluido!"
}
