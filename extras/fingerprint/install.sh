#!/usr/bin/env bash
# Activa el aviso de huella para sudo en la sesión gráfica. No toca sudo ni PAM.
set -euo pipefail
# Sin resolver enlaces: deben apuntar a la carpeta estable del plugin.
directory=$(cd "$(dirname "$0")" && pwd)
config="${XDG_CONFIG_HOME:-$HOME/.config}"
service=sudo-fingerprint.service
mkdir -p "$config/systemd/user"
ln -sfnT "$directory" "$config/sudo-fingerprint"
ln -sfnT "$directory/$service" "$config/systemd/user/$service"
systemctl --user daemon-reload
systemctl --user enable "$service"
systemctl --user restart "$service"
