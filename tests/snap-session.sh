#!/usr/bin/env bash
# PanelWindow necesita el protocolo de capas de Wayland. Ejecutar el plugin
# completo en un Sway privado, sin conexión a las ventanas de la sesión real.
set -euo pipefail
cd "$(dirname "$0")/.."
temporary=$(mktemp -d)
cleanup() {
  if [[ -n ${compositor:-} ]]; then
    kill "$compositor" 2>/dev/null || true
    wait "$compositor" || true
  fi
  rm -rf -- "$temporary"
}
trap cleanup EXIT
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE SWAYSOCK I3SOCK
export HOME="$temporary/home" XDG_RUNTIME_DIR="$temporary" XDG_STATE_HOME="$temporary/state"
export XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache" XDG_DATA_HOME="$HOME/.local/share"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$temporary/bus"
export QT_QPA_PLATFORM=wayland QT_QPA_PLATFORMTHEME=generic QT_QUICK_BACKEND=software
export WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman
ln -s "$PWD" "$temporary/Plugin"
ln -s "${OMARCHY_PATH:-/usr/share/omarchy}"/shell/{Commons,Ui,services} "$temporary/"
cp tests/snap-session.qml "$temporary/shell.qml"
echo 'output * mode 1600x960' > "$temporary/sway.conf"
sway --unsupported-gpu -c "$temporary/sway.conf" > "$temporary/sway.log" 2>&1 &
compositor=$!
export WAYLAND_DISPLAY=wayland-1
for attempt in {1..100}; do
  [[ -S $temporary/$WAYLAND_DISPLAY ]] && break
  kill -0 "$compositor" 2>/dev/null || break
  sleep .025
done
if [[ ! -S $temporary/$WAYLAND_DISPLAY ]] || ! timeout 10 qs -p "$temporary/shell.qml" > "$temporary/test.log" 2>&1 ||
    ! grep -q 'Interrupciones de Spaces verificadas' "$temporary/test.log"; then
  tail -n 35 "$temporary/"*.log >&2
  exit 1
fi
