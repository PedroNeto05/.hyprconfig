#!/bin/bash

# Botao de privacidade da waybar (custom/privacy): instala o helper root que
# bloqueia a webcam e a regra do sudoers para a waybar chama-lo sem senha. O
# microfone e mutado pelo proprio script da waybar (PipeWire, sem root).
configure_privacy() {
  local SRC="$SCRIPT_DIR/modules/post/privacy/camera-privacy"

  echo "Instalando /usr/local/bin/camera-privacy..."
  sudo install -m 755 -o root -g root "$SRC" /usr/local/bin/camera-privacy

  local tmp
  tmp=$(mktemp)
  cat >"$tmp" <<EOF
# Gerado por modules/post/06_privacy.sh (dotfiles): bloqueio da webcam pela
# waybar sem senha. O camera-privacy so aceita block/unblock/status.
$USER ALL=(root) NOPASSWD: /usr/local/bin/camera-privacy
EOF
  if sudo visudo -cqf "$tmp"; then
    sudo install -m 440 -o root -g root "$tmp" /etc/sudoers.d/camera-privacy
  else
    echo "Aviso: regra do sudoers invalida; o botao de privacidade nao vai bloquear a camera."
  fi
  rm -f "$tmp"
}

# Executado direto (bash modules/post/06_privacy.sh): instala so isto.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  SCRIPT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
  configure_privacy
fi
