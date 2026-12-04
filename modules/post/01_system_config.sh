#!/bin/bash

configure_post_installation() {
  echo "Configurando servicos do sistema..."
  sudo systemctl enable udisks2.service || true

  configure_bluetooth

  # TRIM periodico do SSD/NVMe (semanal). Inofensivo em HDD.
  echo "Habilitando fstrim.timer (TRIM semanal do SSD)..."
  sudo systemctl enable fstrim.timer || true

  echo "Habilitando otimizacoes de desempenho/responsividade..."
  if pacman -Qq ananicy-cpp &>/dev/null; then
    # O Hyprland >= 0.57 roda em tempo real (SCHED_RR). Com o
    # cgroup_realtime_workaround ligado (padrao), o ananicy move todo processo
    # RT para o cgroup raiz: o Hyprland sai do session-N.scope do logind e tudo
    # que ele lanca fica "sem sessao" -- poweroff/reboot/suspend do powermenu
    # passam a exigir senha e falham em silencio, e o polkit-gnome morre.
    echo "Desativando o cgroup_realtime_workaround do ananicy-cpp..."
    sudo mkdir -p /etc/ananicy.d
    sudo tee /etc/ananicy.d/ananicy.conf >/dev/null <<'EOF'
# Gerado por modules/post/01_system_config.sh (dotfiles). Mantem o Hyprland,
# que roda em SCHED_RR, dentro da sessao do logind.
cgroup_realtime_workaround = false
EOF
    sudo systemctl enable ananicy-cpp.service || true
    sudo systemctl restart ananicy-cpp.service || true
  fi
  if pacman -Qq earlyoom &>/dev/null; then
    sudo systemctl enable --now earlyoom.service || true
  fi

  # Swap comprimida na RAM. O archinstall costuma criar; se a maquina estiver
  # sem nenhum swap (comum com pouca RAM, ex. 8 GB) o earlyoom mata apps cedo.
  if [ -z "$(swapon --noheadings 2>/dev/null)" ] && [ ! -f /etc/systemd/zram-generator.conf ]; then
    echo "Sem swap: configurando zram (metade da RAM, zstd)..."
    yay -S --needed --noconfirm zram-generator || true
    sudo tee /etc/systemd/zram-generator.conf >/dev/null <<'EOF'
# Gerado por modules/post/01_system_config.sh (dotfiles).
[zram0]
zram-size = ram / 2
compression-algorithm = zstd
EOF
    sudo systemctl daemon-reload
    sudo systemctl start systemd-zram-setup@zram0.service || true
  fi

  # NVIDIA: guarda a VRAM na suspensao/hibernacao (sem isso a sessao pode
  # voltar corrompida ou travar). Valido em desktop e notebook.
  if [ "$HAS_NVIDIA" = true ]; then
    echo "Habilitando servicos de suspensao da NVIDIA..."
    for svc in nvidia-suspend nvidia-hibernate nvidia-resume; do
      systemctl cat "$svc.service" &>/dev/null && sudo systemctl enable "$svc.service" || true
    done
  fi

  if pacman -Qq corectrl &>/dev/null; then
    echo "Configurando regra polkit do CoreCtrl (aplicar perfis sem senha)..."
    sudo tee /etc/polkit-1/rules.d/90-corectrl.rules >/dev/null <<'EOF'
polkit.addRule(function(action, subject) {
    if ((action.id == "org.corectrl.helper.init" ||
         action.id == "org.corectrl.helperkiller.init") &&
        subject.local == true &&
        subject.active == true &&
        subject.isInGroup("wheel")) {
            return polkit.Result.YES;
    }
});
EOF
  fi

  echo "Configurando manutencao automatica do sistema..."
  if pacman -Qq reflector &>/dev/null; then
    echo "Definindo reflector (mirrors do Brasil) e habilitando timer..."
    sudo mkdir -p /etc/xdg/reflector
    sudo tee /etc/xdg/reflector/reflector.conf >/dev/null <<'EOF'
--save /etc/pacman.d/mirrorlist
--country BR,US
--protocol https
--latest 20
--sort rate
EOF
    sudo systemctl enable reflector.timer || true
  fi

  if pacman -Qq pacman-contrib &>/dev/null; then
    echo "Habilitando limpeza automatica do cache do pacman (paccache.timer)..."
    sudo systemctl enable paccache.timer || true
  fi

  echo "Configurando o Flatpak..."
  if command -v flatpak &>/dev/null; then
    echo "Garantindo o repositorio Flathub..."
    flatpak remote-add --if-not-exists flathub \
      https://dl.flathub.org/repo/flathub.flatpakrepo || true

    echo "Definindo permissoes globais do Flatpak (Teclado e Idioma)..."
    flatpak override --user --env=LC_CTYPE=pt_BR.UTF-8
    flatpak override --user --env=GTK_IM_MODULE=cedilla

    echo "Instalando o Flatseal (gerenciador de permissoes do Flatpak)..."
    flatpak install -y flathub com.github.tchx84.Flatseal ||
      echo "Aviso: falha ao instalar o Flatseal."
  else
    echo "Aviso: Flatpak nao encontrado. Pulando configuracao do Flatpak."
  fi

  echo "Alterando shell padrao para fish..."
  if command -v fish &>/dev/null; then
    sudo chsh -s /usr/bin/fish "$USER"
  else
    echo "Fish nao esta instalado."
  fi

  if [ "$INSTALL_PLYMOUTH" = true ] && command -v plymouth-set-default-theme &>/dev/null; then
    configure_plymouth
  fi

  if [ "$INSTALL_GAMING" = true ]; then
    echo "Configurando ambiente de jogos..."

    if [ "$CACHYOS_AVAILABLE" = true ] && pacman -Qq linux-cachyos &>/dev/null; then
      if [ -d /boot/grub ]; then
        echo "Regenerando o GRUB para incluir o kernel CachyOS..."
        sudo grub-mkconfig -o /boot/grub/grub.cfg || true
        echo "Kernel CachyOS instalado. Para torna-lo padrao de boot, veja o README."
      fi
    fi

    if getent group gamemode &>/dev/null; then
      echo "Adicionando $USER ao grupo gamemode..."
      sudo usermod -aG gamemode "$USER" || true
    fi
  elif pacman -Qq docker &>/dev/null; then
    # Docker so vem no modo padrao (PKG_DESKTOP). O socket sobe o daemon sob
    # demanda, entao nao pesa no boot.
    echo "Habilitando o Docker (docker.socket)..."
    sudo systemctl enable docker.socket || true
    if getent group docker &>/dev/null; then
      echo "Adicionando $USER ao grupo docker (vale no proximo login)..."
      sudo usermod -aG docker "$USER" || true
    fi
  fi

  if [ "$INSTALL_GRUB_BTRFS" = true ]; then
    echo "Habilitando servico grub-btrfsd..."
    sudo systemctl enable --now grub-btrfsd
    echo "Regenerando configuracao do GRUB..."
    sudo grub-mkconfig -o /boot/grub/grub.cfg
  fi

  if pacman -Qq sddm &>/dev/null; then
    echo "Ativando o servico do SDDM (display manager padrao)..."
    sudo systemctl enable sddm
  fi

  echo "Configurando diretorios padrao de usuario e Nautilus..."
  if command -v xdg-user-dirs-update &>/dev/null; then
    xdg-user-dirs-update
  fi

  if command -v nautilus &>/dev/null; then
    nautilus -q || true
  fi

  if command -v xdg-mime &>/dev/null; then
    xdg-mime default org.gnome.Nautilus.desktop inode/directory
  fi

  echo "Sincronizando dependencias Python (uv) no Nautilus custom scripts..."
  local NAUTILUS_DIR="$HOME/.config/nautilus-custom-scripts"
  if [ -d "$NAUTILUS_DIR" ]; then
    if command -v uv &>/dev/null; then
      echo "Comando uv encontrado. Iniciando sync..."
      (
        cd "$NAUTILUS_DIR" || exit 1
        uv sync || echo "Aviso: Falha ao rodar uv sync. O script vai continuar."
      )
    else
      echo "Erro: O pacote 'uv' nao foi encontrado no sistema."
    fi
  else
    echo "Diretorio $NAUTILUS_DIR nao encontrado."
  fi

  # O pre.sh so clona o TPM (o tmux ainda nao esta instalado la). Aqui baixa os
  # plugins do ~/.tmux.conf (tema, resurrect, continuum) sem precisar do prefix + I;
  # o script do TPM nao exige um servidor tmux rodando e pula os ja instalados.
  local TPM_INSTALL="$HOME/.tmux/plugins/tpm/bin/install_plugins"
  if command -v tmux &>/dev/null && [ -x "$TPM_INSTALL" ] && [ -f "$HOME/.tmux.conf" ]; then
    echo "Instalando plugins do tmux via TPM..."
    "$TPM_INSTALL" || echo "Aviso: falha ao instalar plugins do tmux (use prefix + I no tmux)."
  fi

  configure_voxtype

  configure_privacy

  configure_battery_limit

  configure_laptop

  local INSTALLER="$SCRIPT_DIR/modules/post/02_daemons.sh"
  if [ -f "$INSTALLER" ]; then
    echo "Iniciando ativacao dos servicos via 02_daemons.sh..."
    bash "$INSTALLER"
  else
    echo "Erro: O script $INSTALLER nao foi encontrado."
  fi

  echo "Instalacao e configuracao concluidas com sucesso!"
}

# Plymouth: tema, hook no initramfs (sem ele a animacao so aparece no fim do
# boot) e "quiet splash" no GRUB. Idempotente: rodar de novo nao duplica nada.
# Em notebook hibrido a tela interna esta na iGPU, entao o Plymouth funciona
# pelo KMS da Intel/AMD mesmo com NVIDIA.
configure_plymouth() {
  local theme
  theme=$(plymouth-set-default-theme -l | grep -m1 green | awk '{print $1}')
  if [ -n "$theme" ]; then
    echo "Definindo o tema do Plymouth: $theme"
    sudo plymouth-set-default-theme "$theme"
  else
    echo "Tema green-blocks nao encontrado; mantendo o tema padrao do Plymouth."
  fi

  local conf=/etc/mkinitcpio.conf
  if [ -f "$conf" ] && ! grep -qE '^HOOKS=\(.*\bplymouth\b' "$conf"; then
    echo "Adicionando o hook plymouth ao mkinitcpio (logo apos udev/systemd)..."
    sudo sed -i -E '/^HOOKS=\(/ s/\b(udev|systemd)\b/& plymouth/' "$conf"
    grep -qE '^HOOKS=\(.*\bplymouth\b' "$conf" ||
      echo "Aviso: HOOKS sem udev/systemd; adicione 'plymouth' a mao em $conf."
  fi
  echo "Regenerando o initramfs..."
  sudo mkinitcpio -P || echo "Aviso: falha ao regenerar o initramfs."

  local grub=/etc/default/grub opt changed=false
  if [ ! -f "$grub" ]; then
    echo "Aviso: GRUB nao encontrado; adicione 'quiet splash' a linha de boot do seu bootloader (veja o README)."
    return
  fi
  if ! grep -q '^GRUB_CMDLINE_LINUX_DEFAULT="' "$grub"; then
    echo 'GRUB_CMDLINE_LINUX_DEFAULT="quiet splash"' | sudo tee -a "$grub" >/dev/null
    changed=true
  fi
  for opt in quiet splash; do
    if ! grep -qE "^GRUB_CMDLINE_LINUX_DEFAULT=\"([^\"]* )?$opt( [^\"]*)?\"" "$grub"; then
      echo "Adicionando '$opt' a linha de boot do GRUB..."
      sudo sed -i -E "s/^(GRUB_CMDLINE_LINUX_DEFAULT=\"[^\"]*)\"/\1 $opt\"/; s/^(GRUB_CMDLINE_LINUX_DEFAULT=\") /\1/" "$grub"
      changed=true
    fi
  done
  if [ "$changed" = true ] && [ -d /boot/grub ]; then
    sudo grub-mkconfig -o /boot/grub/grub.cfg
  fi
}
