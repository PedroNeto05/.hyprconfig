#!/bin/bash
#
# Configuracao especifica de notebook. So roda quando IS_LAPTOP=true
# (definido por collect_laptop_packages em modules/install/00_hardware.sh).
#
# Cobre: modos de energia, controle termico, GPU hibrida, comportamento da
# tampa (lid switch) e acao de bateria critica.
#
# Nada aqui e amarrado a um modelo: tudo depende do que o hardware expoe
# (platform_profile, EPP, GPU secundaria). O unico caso de fabricante e o
# acer-wmi, que so e ajustado em Acer Nitro/Predator e so se o kernel ainda
# nao tiver liberado os perfis sozinho.

# Acer Nitro/Predator: o acer-wmi so expoe os modos do NitroSense/PredatorSense
# (platform_profile) nos modelos da tabela de quirks do kernel. Nos demais
# (ex.: Nitro 5 AN515-56/57 no kernel 6.18) a opcao predator_v4=1 libera os
# modos. Ela anuncia sempre os 5 (Eco, Silencioso, Equilibrado, Desempenho,
# Turbo) sem perguntar ao firmware; o "power-mode probe" filtra os que o
# firmware aceita (no AN515-57 o Eco fica de fora). A opcao so e
# gravada se resolver; em modelo ja suportado ela nao e usada, porque
# substituiria o quirk especifico do modelo pelo generico.
enable_acer_gaming_profiles() {
  local PP=/sys/firmware/acpi/platform_profile
  local CONF=/etc/modprobe.d/acer-wmi-gaming.conf
  local vendor product

  [ -e "$PP" ] && return 0
  vendor=$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null)
  product=$(cat /sys/class/dmi/id/product_name 2>/dev/null)
  [[ "$vendor" == Acer* && "$product" =~ (Nitro|Predator) ]] || return 0

  if ! modinfo -p acer_wmi 2>/dev/null | grep -q '^predator_v4'; then
    echo "Aviso: o acer-wmi deste kernel nao tem a opcao predator_v4; modos de energia so via EPP."
    return 0
  fi

  echo "Acer $product sem perfis de energia no kernel: ativando acer_wmi predator_v4=1..."
  sudo tee "$CONF" >/dev/null <<'EOF'
# Gerado por modules/post/03_laptop.sh (dotfiles). Libera os modos de energia
# do NitroSense/PredatorSense (platform_profile) em Acer Nitro/Predator que
# ainda nao estao na tabela de quirks do acer-wmi.
options acer_wmi predator_v4=1
EOF

  if sudo modprobe -r acer_wmi 2>/dev/null && sudo modprobe acer_wmi; then
    if [ -e "$PP" ]; then
      echo "Perfis do firmware liberados: $(cat "${PP}_choices")"
    else
      echo "Aviso: predator_v4 nao liberou perfis neste modelo; desfazendo."
      sudo rm -f "$CONF"
      sudo modprobe -r acer_wmi 2>/dev/null && sudo modprobe acer_wmi
    fi
  else
    echo "acer_wmi em uso: a opcao vale a partir do proximo boot."
  fi
}

# Modos de energia para a waybar: os que o firmware do notebook aceita (no
# Acer Nitro 5: Silencioso / Equilibrado / Desempenho / Turbo, como no NitroSense).
# Substitui o power-profiles-daemon: ele so tem 3 perfis e regrava o
# platform_profile por conta propria, brigando com o modo Desempenho
# (balanced-performance). Ver modules/post/laptop/power-mode.
configure_power_modes() {
  local SRC="$SCRIPT_DIR/modules/post/laptop/power-mode"

  if systemctl cat power-profiles-daemon.service &>/dev/null; then
    echo "Desativando o power-profiles-daemon (substituido pelo power-mode)..."
    sudo systemctl disable --now power-profiles-daemon.service 2>/dev/null || true
    sudo systemctl mask power-profiles-daemon.service || true
  fi

  echo "Instalando /usr/local/bin/power-mode..."
  sudo install -m 755 -o root -g root "$SRC" /usr/local/bin/power-mode

  # A waybar troca o modo com "sudo -n power-mode ..." sem pedir senha. O
  # helper so aceita os comandos e modos fixos dele.
  local tmp
  tmp=$(mktemp)
  cat >"$tmp" <<EOF
# Gerado por modules/post/03_laptop.sh (dotfiles): troca do modo de energia
# pela waybar sem senha. O power-mode valida os argumentos.
$USER ALL=(root) NOPASSWD: /usr/local/bin/power-mode
EOF
  if sudo visudo -cqf "$tmp"; then
    sudo install -m 440 -o root -g root "$tmp" /etc/sudoers.d/power-mode
  else
    echo "Aviso: regra do sudoers invalida; o modulo da waybar vai pedir senha."
  fi
  rm -f "$tmp"

  # Reaplica o modo escolhido no boot (o firmware e o EPP voltam ao padrao)...
  sudo tee /etc/systemd/system/power-mode-restore.service >/dev/null <<'EOF'
# Gerado por modules/post/03_laptop.sh (dotfiles).
[Unit]
Description=Reaplica o modo de energia escolhido (power-mode)

[Service]
Type=oneshot
ExecStart=/usr/local/bin/power-mode restore

[Install]
WantedBy=multi-user.target
EOF
  # ...e ao ligar/desligar da tomada: alguns firmwares (Acer, por exemplo)
  # trocam o perfil sozinhos ou recusam o Turbo na bateria; ao voltar para a
  # tomada o modo escolhido e reaplicado.
  sudo tee /etc/udev/rules.d/90-power-mode.rules >/dev/null <<'EOF'
# Gerado por modules/post/03_laptop.sh (dotfiles).
SUBSYSTEM=="power_supply", ATTR{type}=="Mains", ACTION=="change", RUN+="/usr/local/bin/power-mode restore"
EOF
  sudo udevadm control --reload || true
  sudo systemctl daemon-reload
  sudo systemctl enable power-mode-restore.service || true

  # Testa quais perfis o firmware aceita de verdade (o kernel pode anunciar
  # perfis que o firmware recusa, ex.: Eco no Acer Nitro 5) e gera o menu da
  # waybar. So testa na tomada; na bateria o teste fica para o proximo boot na
  # tomada (power-mode-restore.service).
  echo "Testando os modos de energia do firmware..."
  if ! sudo /usr/local/bin/power-mode probe; then
    echo "Aviso: ligue o carregador e rode 'sudo power-mode probe' (ou reinicie na tomada)."
  fi
  sudo /usr/local/bin/power-mode restore || true

  local modes
  modes=$(/usr/local/bin/power-mode list | tr '\n' ' ')
  echo "Modos de energia disponiveis: ${modes:-nenhum (o modulo da waybar fica oculto)}"
}

configure_laptop() {
  if [ "$IS_LAPTOP" != true ]; then
    echo "Chassi desktop: pulando configuracao de notebook."
    return
  fi

  echo "Configurando ambiente de notebook..."

  # --- Modos de energia -------------------------------------------------------
  enable_acer_gaming_profiles
  configure_power_modes

  # --- Controle termico (Intel) ---------------------------------------------
  if pacman -Qq thermald &>/dev/null; then
    echo "Habilitando thermald (gerenciamento termico Intel)..."
    sudo systemctl enable --now thermald.service || true
  fi

  # --- GPU hibrida -----------------------------------------------------------
  if pacman -Qq switcheroo-control &>/dev/null; then
    echo "Habilitando switcheroo-control (GPU hibrida)..."
    sudo systemctl enable --now switcheroo-control.service || true
  fi

  # Dynamic Boost da NVIDIA (RTX 30+ de notebook): o nvidia-powerd remaneja
  # potencia da CPU para a GPU durante jogos. Notebook sem suporte apenas
  # registra que nao ha o recurso.
  if [ "$HAS_NVIDIA" = true ] && systemctl cat nvidia-powerd.service &>/dev/null; then
    echo "Habilitando nvidia-powerd (Dynamic Boost)..."
    sudo systemctl enable nvidia-powerd.service || true
  fi

  # --- Sensores (rotacao de tela / luz ambiente) -----------------------------
  if pacman -Qq iio-sensor-proxy &>/dev/null; then
    echo "Habilitando iio-sensor-proxy (acelerometro / sensor de luz)..."
    sudo systemctl enable --now iio-sensor-proxy.service || true
  fi

  # --- Comportamento da tampa ------------------------------------------------
  # Na bateria: suspende. Na tomada: apenas bloqueia (permite deixar download ou
  # compilacao rodando de tampa fechada). Com monitor externo ligado o Hyprland
  # cuida de desligar so o painel interno ao fechar a tampa (ver
  # hypr/laptop.lua), por isso "docked" fica em ignore aqui.
  echo "Configurando acao da tampa (systemd-logind)..."
  sudo mkdir -p /etc/systemd/logind.conf.d
  sudo tee /etc/systemd/logind.conf.d/90-laptop-lid.conf >/dev/null <<'EOF'
[Login]
HandleLidSwitch=suspend
HandleLidSwitchExternalPower=lock
HandleLidSwitchDocked=ignore
EOF

  # --- Bateria critica -------------------------------------------------------
  # Desliga a maquina em 3% em vez de deixar o kernel morrer sem sincronizar.
  # Troque para HybridSleep se voce tiver swap >= RAM configurado para hibernar.
  if pacman -Qq upower &>/dev/null; then
    echo "Configurando acao de bateria critica (UPower)..."
    sudo mkdir -p /etc/UPower
    if [ -f /etc/UPower/UPower.conf ]; then
      sudo sed -i \
        -e 's/^#\?PercentageLow=.*/PercentageLow=20/' \
        -e 's/^#\?PercentageCritical=.*/PercentageCritical=8/' \
        -e 's/^#\?PercentageAction=.*/PercentageAction=3/' \
        -e 's/^#\?CriticalPowerAction=.*/CriticalPowerAction=PowerOff/' \
        /etc/UPower/UPower.conf
      sudo systemctl restart upower.service || true
    fi
  fi

  echo "Configuracao de notebook concluida."
}
