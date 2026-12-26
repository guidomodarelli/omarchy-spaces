#!/usr/bin/env bash
# Ejecutar una prueba y sus hijos en una unidad propia, con bus y datos privados.
set -euo pipefail
directory=$(cd "$(dirname "$0")" && pwd)
unit="spaces-test-$(cat /proc/sys/kernel/random/uuid)"
launcher=()
if [[ -S ${XDG_RUNTIME_DIR:-}/systemd/private ]]; then
  launcher=(systemd-run --user --scope --expand-environment=no --quiet --description="Prueba aislada de Spaces" --unit="$unit")
fi
fallback=${WAYLAND_DISPLAY:-}
if [[ -n $fallback && $fallback != /* ]]; then fallback="${XDG_RUNTIME_DIR:-}/$fallback"; fi
# Hyprland incluye la firma completa en sus sockets Unix (108 bytes).
temporary=$(mktemp -d /tmp/sp.XXXXXXXX)
mkdir -p "$temporary/home/.config"
cleanup_session() {
  # Un exec puede reemplazar la shell que instaló las trampas del compositor.
  local detail
  if (( ${#launcher[@]} )) && ! detail=$(systemctl --user stop "$unit.scope" 2>&1); then
    # Si el último hijo ya terminó, systemd habrá retirado la unidad.
    if [[ $(systemctl --user show "$unit.scope" -p LoadState --value) != not-found ]]; then
      echo "Spaces: no se pudo cerrar $unit.scope. $detail" >&2
      exit 1
    fi
  fi
  rm -rf -- "$temporary"
}
trap cleanup_session EXIT
"${launcher[@]}" env -u WAYLAND_DISPLAY -u WAYLAND_SOCKET -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE \
  -u SWAYSOCK -u I3SOCK -u DBUS_SESSION_BUS_ADDRESS -u XAUTHORITY -u NOTIFY_SOCKET \
  HOME="$temporary/home" XDG_RUNTIME_DIR="$temporary" XDG_CONFIG_HOME="$temporary/home/.config" \
  XDG_STATE_HOME="$temporary/state" XDG_CACHE_HOME="$temporary/cache" XDG_DATA_HOME="$temporary/data" \
  SPACES_PARENT_SOCKET="$fallback" SPACES_TEST_SESSION=private QT_QPA_PLATFORMTHEME=generic HYPRLAND_NO_SD_NOTIFY=1 HYPRLAND_NO_SD_VARS=1 \
  dbus-run-session --config-file="$directory/session.conf" -- "$@"
