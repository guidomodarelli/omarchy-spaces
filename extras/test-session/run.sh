#!/usr/bin/env bash
# Ejecutar una prueba y sus hijos en una unidad propia, con bus y datos privados.
set -euo pipefail
directory=$(cd "$(dirname "$0")" && pwd)
unit="spaces-test-$(cat /proc/sys/kernel/random/uuid)"
launcher=()
if [[ -S ${XDG_RUNTIME_DIR:-}/systemd/private ]]; then
  launcher=(systemd-run --user --scope --quiet --description="Prueba aislada de Spaces" --unit="$unit")
fi
fallback=${WAYLAND_DISPLAY:-}
if [[ -n $fallback && $fallback != /* ]]; then fallback="${XDG_RUNTIME_DIR:-}/$fallback"; fi
temporary=$(mktemp -d)
mkdir -p "$temporary/home/.config"
trap 'rm -rf -- "$temporary"' EXIT
"${launcher[@]}" env -u WAYLAND_DISPLAY -u WAYLAND_SOCKET -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE \
  -u SWAYSOCK -u I3SOCK -u DBUS_SESSION_BUS_ADDRESS -u XAUTHORITY -u NOTIFY_SOCKET \
  HOME="$temporary/home" XDG_RUNTIME_DIR="$temporary" XDG_CONFIG_HOME="$temporary/home/.config" \
  XDG_STATE_HOME="$temporary/state" XDG_CACHE_HOME="$temporary/cache" XDG_DATA_HOME="$temporary/data" \
  SPACES_PARENT_SOCKET="$fallback" SPACES_TEST_SESSION=private QT_QPA_PLATFORMTHEME=generic HYPRLAND_NO_SD_NOTIFY=1 HYPRLAND_NO_SD_VARS=1 \
  dbus-run-session --config-file="$directory/session.conf" -- "$@"
