#!/usr/bin/env bash
# Escritorio de prueba completo: Hyprland privado con los atajos de Omarchy,
# Spaces y las ventanas que pide cada script. Así ninguna pulsación llega a la
# sesión real y no hace falta preparar un escritorio a mano.
#
# Con SPACES_TRACE=1 muestra cada paso del script.
# Uso: desktop-session.sh [--windows N] [--other-desktop N] [--tiled N] script [argumentos]
set -euo pipefail
if [[ ${SPACES_TEST_SESSION:-} != private ]]; then
  exec bash "$(dirname "$0")/../extras/test-session/run.sh" bash "$0" "$@"
fi
windows=0 other_desktop= tiled=
while [[ ${1:-} == --* ]]; do
  case $1 in
    --windows) windows=$2 ;;
    --other-desktop) other_desktop=$2 ;;
    --tiled) tiled=$2 ;;
    *) echo "desktop-session.sh: opción desconocida $1" >&2; exit 2 ;;
  esac
  shift 2
done
script=$(realpath "$1")
shift
cd "$(dirname "$0")/.."
export OMARCHY_PATH="${OMARCHY_PATH:-/usr/share/omarchy}" QT_QPA_PLATFORM=wayland
source tests/headless-parent.sh

plugins="$XDG_CONFIG_HOME/omarchy/plugins"
mkdir -p "$plugins" "$XDG_RUNTIME_DIR/bin" "$XDG_RUNTIME_DIR/shell"
ln -s "$PWD" "$plugins/gmodarelli.spaces"
for extra in snap titlebars; do bash "extras/$extra/build.sh" >"$XDG_RUNTIME_DIR/$extra.log" 2>&1 || {
  cat "$XDG_RUNTIME_DIR/$extra.log" >&2; exit 1; }
done

# El ayudante del touchpad lee el dispositivo físico: acá no debe arrancar.
printf '#!/bin/sh\nexit 0\n' > "$XDG_RUNTIME_DIR/bin/flock"
# Solo Spaces, sin bloqueo, energía ni otros servicios del shell de Omarchy.
ln -s "$PWD" "$XDG_RUNTIME_DIR/shell/Plugin"
ln -s "$OMARCHY_PATH"/shell/{Commons,Ui,services,plugins} "$XDG_RUNTIME_DIR/shell/"
printf 'import Quickshell\nimport "Plugin"\nShellRoot { Spaces { } }\n' > "$XDG_RUNTIME_DIR/shell/shell.qml"
cat > "$XDG_RUNTIME_DIR/bin/omarchy-shell" <<COMMAND
#!/bin/sh
[ "\$1" = -q ] && shift
exec qs -p "$XDG_RUNTIME_DIR/shell/shell.qml" ipc call "\$@"
COMMAND
chmod +x "$XDG_RUNTIME_DIR/bin/"*
export PATH="$XDG_RUNTIME_DIR/bin:$PATH"

# Los mismos archivos que guarda Omarchy al elegir el diseño de un escritorio.
layouts="$XDG_STATE_HOME/omarchy/workspace-layouts"
mkdir -p "$layouts"
echo 'o.workspace_mode({ default = "floating" })' > "$layouts/default.lua"
layout_files="\"$layouts/default.lua\""
if [[ -n $tiled ]]; then
  echo "o.workspace_mode({ workspace = \"$tiled\", mode = \"dwindle\" })" > "$layouts/$tiled.lua"
  layout_files+=", \"$layouts/$tiled.lua\""
fi

cat > "$XDG_RUNTIME_DIR/hyprland.lua" <<LUA
hl.monitor({ output = "", mode = "1600x960@60", position = "0x0", scale = 1 })
dofile("$OMARCHY_PATH/default/hypr/bootstrap.lua")
require("default.hypr.helpers")
require("default.hypr.monitor-workspaces")
require("default.hypr.bindings.tiling")
require("default.hypr.bindings.utilities")
require("default.hypr.gestures")
require("default.hypr.looknfeel")
require("default.hypr.qconsole")
require("default.hypr.input")
require("default.hypr.windows")
omarchy_spaces_options = { glass = "balanced", floating_only = $([[ -n $tiled ]] && echo false || echo true) }
dofile("$plugins/gmodarelli.spaces/hypr/spaces.lua")
hl.config({
  animations = { enabled = ${ANIMATIONS:-true} },
  input = { follow_mouse = 0, resolve_binds_by_sym = true },
})
require("default.hypr.workspace-modes")
for _, file in ipairs({ ${layout_files} }) do dofile(file) end
require("default.hypr.workspace-modes").apply()
LUA
start_compositor
errors=$(hyprctl configerrors)
[[ -z $errors ]] || { echo "La configuración de prueba tiene errores: $errors" >&2; exit 1; }
# Sin un teclado las capas no reciben el foco, y sin un puntero las
# aplicaciones no reciben sus eventos aunque el cursor se mueva.
wtype -s 600000 &
python3 tests/virtual-pointer.py &
timing=()
if [[ -n ${SPACES_TIMING:-} ]]; then
  export QSG_RENDER_TIMING=1
  timing=(--log-rules "qt.scenegraph.time.renderloop.debug=true")
fi
qs -p "$XDG_RUNTIME_DIR/shell/shell.qml" "${timing[@]}" >"$XDG_RUNTIME_DIR/shell.log" 2>&1 &

mapped() { hyprctl -j clients | jq '[.[] | select(.mapped)] | length'; }
open_window() {
  local count
  count=$(mapped)
  foot --app-id="escritorio-$1" -o "colors-dark.background=$2" sleep 600 >/dev/null 2>&1 &
  for attempt in {1..100}; do
    (($(mapped) == count)) || return 0
    sleep .03
  done
  echo "No apareció la ventana de prueba $1." >&2
  exit 1
}
if [[ -n $other_desktop ]]; then
  hyprctl dispatch "hl.dsp.focus({ workspace = \"$other_desktop\" })" >/dev/null
  open_window vecina 406040
  hyprctl dispatch 'hl.dsp.focus({ workspace = "1" })' >/dev/null
fi
colors=(604040 404060 606040 406060)
for ((index = 0; index < windows; index++)); do open_window "$index" "${colors[index % 4]}"; done
for attempt in {1..100}; do
  if omarchy-shell gmodarelli.spaces status 2>/dev/null |
      jq -e --argjson windows "$windows" '.opened == false and .workspace == 1 and .windows == $windows' >/dev/null 2>&1; then
    ready=1
    break
  fi
  sleep .05
done
if [[ -z ${ready:-} ]]; then
  echo "Spaces no quedó listo en el escritorio de prueba." >&2
  tail -20 "$XDG_RUNTIME_DIR/shell.log" >&2
  exit 1
fi
sleep .5
result=0
SPACES_DESKTOP=ready bash ${SPACES_TRACE:+-x} "$script" "$@" || result=$?
if ((result)); then
  echo "Falló $(basename "$script") (código $result). Estado: $(omarchy-shell gmodarelli.spaces status | jq -c '{opened,closing,mode,workspace,windows,reveal}')" >&2
  grep -E 'ReferenceError|TypeError|Binding loop' "$XDG_RUNTIME_DIR/shell.log" >&2 || true
fi
exit "$result"
