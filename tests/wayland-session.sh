#!/usr/bin/env bash
# PanelWindow necesita el protocolo de capas de Wayland. Ejecutar el plugin
# completo en un Sway privado, sin conexión a las ventanas de la sesión real.
set -euo pipefail
cd "$(dirname "$0")/.."
temporary=$(mktemp -d)
cleanup() {
  if [[ -n ${keyboard:-} ]]; then
    kill "$keyboard" 2>/dev/null || true
    wait "$keyboard" || true
  fi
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
export OMARCHY_PATH="${OMARCHY_PATH:-/usr/share/omarchy}"
ln -s "$PWD" "$temporary/Plugin"
ln -s "$OMARCHY_PATH"/shell/{Commons,Ui,services,plugins} "$temporary/"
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

# Una lista XDG propia hace reproducible el paso entre categorías sin leer
# aplicaciones ni archivos recientes del usuario.
export XDG_DATA_DIRS="$temporary/share"
mkdir -p "$XDG_DATA_DIRS/applications"
for i in {1..73}; do
  if (( i <= 6 )); then category=Network
  elif (( i <= 19 )); then category=Office
  elif (( i <= 32 )); then category=Audio
  elif (( i <= 33 )); then category=Game
  else category=Utility
  fi
  printf '[Desktop Entry]\nType=Application\nName=App %02d\nIcon=/usr/share/icons/hicolor/48x48/apps/omarchy-browser.png\nExec=true\nCategories=%s;\n' \
    "$i" "$category" > "$XDG_DATA_DIRS/applications/test-$i.desktop"
done
cp tests/start-menu.qml "$temporary/shell.qml"
if ! timeout -k 1 12 qs -p "$temporary/shell.qml" > "$temporary/menu.log" 2>&1 ||
    ! grep -q 'Cierre de Inicio verificado' "$temporary/menu.log" ||
    ! grep -q 'Interrupciones de Inicio verificadas' "$temporary/menu.log" ||
    ! grep -q 'Cambios de escritorio verificados' "$temporary/menu.log" ||
    grep -q 'Binding loop detected' "$temporary/menu.log"; then
  echo "Inicio no completó las pruebas de desplazamiento y cierre en Wayland." >&2
  tail -n 35 "$temporary/menu.log" >&2
  exit 1
fi

if command -v wtype >/dev/null && command -v c++ >/dev/null && pkg-config --exists Qt6Quick; then
  mkdir -p "$HOME/.config/omarchy/"{plugins,extensions}
  ln -s "$PWD" "$HOME/.config/omarchy/plugins/gmodarelli.spaces"
  ln -s "$PWD/extras/desktop/omarchy-menu.jsonc" "$HOME/.config/omarchy/extensions/omarchy-menu.jsonc"
  # La ventana del menú necesita un teclado Wayland para adquirir el foco.
  # Registrar uno sin pulsar teclas en el compositor privado.
  wtype -s 30000 &
  keyboard=$!
  mkdir -p "$HOME/Documents"
  touch "$HOME/Documents/"{"Cálculos de enero.ods","2024-01-15 informe.pdf","2+4.txt","<b>texto.txt"}
  cp extras/desktop/glass.toml "$HOME/.config/omarchy/shell.toml"
  cp tests/search-panel.qml "$temporary/shell.qml"
  if ! timeout -k 1 15 qs -p "$temporary/shell.qml" > "$temporary/search.log" 2>&1 ||
      ! grep -q 'Búsqueda y reapertura verificadas' "$temporary/search.log" ||
      ! grep -q 'Centrado horizontal verificado' "$temporary/search.log" ||
      ! grep -q 'Cesión del teclado verificada' "$temporary/search.log" ||
      ! grep -q 'Interrupciones de Buscar verificadas' "$temporary/search.log" ||
      grep -Eq 'Binding loop detected|ReferenceError|TypeError' "$temporary/search.log"; then
    echo "Buscar no completó las pruebas de entrada y cierre en Wayland." >&2
    tail -n 40 "$temporary/search.log" >&2
    exit 1
  fi
  cp tests/scroll-session.qml "$temporary/shell.qml"
  if ! timeout -k 1 25 qs -p "$temporary/shell.qml" > "$temporary/scroll.log" 2>&1 ||
      ! grep -q 'Cierre de aviso verificado' "$temporary/scroll.log" ||
      ! grep -q 'Cambio de lista verificado' "$temporary/scroll.log" ||
      ! grep -q 'Desplazamiento del menú verificado' "$temporary/scroll.log" ||
      grep -q 'Binding loop detected' "$temporary/scroll.log"; then
    echo "No se verificó la aceleración de listas en la sesión privada de Omarchy." >&2
    tail -n 35 "$temporary/scroll.log" >&2
    exit 1
  fi
fi
