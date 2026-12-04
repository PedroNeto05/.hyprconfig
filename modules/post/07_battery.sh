#!/bin/bash

# Limite de carga da bateria (80%) pela waybar (custom/battery-limit). Instala
# o helper root, a regra do sudoers e o servico que reaplica a escolha no boot
# e na volta da suspensao. Ver modules/post/battery/battery-limit.
#
# Notebooks Acer nao expoem charge_control_end_threshold no kernel; o limite de
# 80% do firmware sai pelo modulo acer-wmi-battery (AUR). Ele so e instalado se
# o firmware tiver a interface WMI de bateria da Acer (GUID abaixo), nao pelo
# nome do modelo.
ACER_BATTERY_WMI_GUID=79772EC5-04B1-4BFD-843C-61E7F77B6CC9

configure_battery_limit() {
  local SRC="$SCRIPT_DIR/modules/post/battery/battery-limit"

  if ! ls /sys/class/power_supply/BAT* &>/dev/null; then
    return 0 # desktop
  fi

  if ! ls /sys/class/power_supply/BAT*/charge_control_end_threshold &>/dev/null &&
    ls /sys/bus/wmi/devices/ 2>/dev/null | grep -qi "^$ACER_BATTERY_WMI_GUID"; then
    echo "Firmware Acer com limite de carga: instalando acer-wmi-battery-dkms..."
    yay -S --needed --noconfirm acer-wmi-battery-dkms &&
      sudo modprobe acer_wmi_battery ||
      echo "Aviso: acer-wmi-battery nao carregou; o limite de carga fica indisponivel."
  fi

  echo "Instalando /usr/local/bin/battery-limit..."
  sudo install -m 755 -o root -g root "$SRC" /usr/local/bin/battery-limit

  local tmp
  tmp=$(mktemp)
  cat >"$tmp" <<EOF
# Gerado por modules/post/07_battery.sh (dotfiles): limite de carga da bateria
# pela waybar sem senha. O battery-limit so aceita on/off/status/restore.
$USER ALL=(root) NOPASSWD: /usr/local/bin/battery-limit
EOF
  if sudo visudo -cqf "$tmp"; then
    sudo install -m 440 -o root -g root "$tmp" /etc/sudoers.d/battery-limit
  else
    echo "Aviso: regra do sudoers invalida; o modulo da waybar nao vai limitar a carga."
  fi
  rm -f "$tmp"

  # Muitos firmwares esquecem o limite no boot ou na suspensao.
  sudo tee /etc/systemd/system/battery-limit-restore.service >/dev/null <<'EOF'
# Gerado por modules/post/07_battery.sh (dotfiles).
[Unit]
Description=Reaplica o limite de carga da bateria (battery-limit)
After=systemd-modules-load.service suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target

[Service]
Type=oneshot
ExecStart=/usr/local/bin/battery-limit restore

[Install]
WantedBy=multi-user.target suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target
EOF
  sudo systemctl daemon-reload
  sudo systemctl enable battery-limit-restore.service || true
  sudo /usr/local/bin/battery-limit restore || true
}

# Executado direto (bash modules/post/07_battery.sh): instala so isto.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  SCRIPT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
  configure_battery_limit
fi
