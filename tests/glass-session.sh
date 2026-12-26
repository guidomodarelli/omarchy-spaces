#!/usr/bin/env bash
# Integración en un compositor anidado. Foot aporta superficies Wayland con
# los mismos identificadores que vimos en la captura y las preferencias.
set -euo pipefail
if [[ ${SPACES_TEST_SESSION:-} != private ]]; then
  exec bash "$(dirname "$0")/../extras/test-session/run.sh" bash "$0" "$@"
fi
cd "$(dirname "$0")/.."
source tests/headless-parent.sh
configure() {
  cat > "$XDG_RUNTIME_DIR/hyprland.lua" <<LUA
hl.monitor({ output = "", mode = "1100x720@60", position = "0x0", scale = 1 })
dofile("/usr/share/omarchy/default/hypr/bootstrap.lua")
require("default.hypr.helpers")
require("default.hypr.looknfeel")
require("default.hypr.apps.terminals")
hl.window_rule({ match = { class = "^flameshot$" }, float = true, size = {600, 400} })
-- Una ventana que toma el foco durante el mapeo deja la captura flotando.
local interrupt_capture = false
hl.on("window.open", function(window)
  if window.class ~= "flameshot" or window.title ~= "flameshot" then return end
  local function select_settings()
    hl.dispatch(hl.dsp.window.fullscreen({ window = window, mode = "fullscreen", action = "unset" }))
    hl.dispatch(hl.dsp.focus({ window = "title:^Configuration$" }))
  end
  select_settings()
  if interrupt_capture then
    hl.timer(select_settings, { type = "oneshot", timeout = 20 })
  end
  interrupt_capture = true
end)
dofile("$PWD/hypr/flameshot.lua")
assert(loadfile("$PWD/hypr/focus-highlight.lua"))(dofile("$PWD/hypr/window-options.lua"))
assert(loadfile("$PWD/hypr/glass.lua"))("$1")
require("default.hypr.toggles.bar-glassy")
o.window(".*", { opacity = "0.95 0.95 0.95" })
-- Los escritorios flotantes de Omarchy imponen el 100 % incluso a Foot y Folio.
o.window({ tag = "terminal" }, { opacity = "1 override 1 override" })
o.window("folio", { opacity = "1 override 1 override" })
hl.config({ animations = { enabled = $2 }, input = { resolve_binds_by_sym = true } })
LUA
}
# Probar el atajo sin enviar una captura al servicio D-Bus de la sesión real.
cat > "$XDG_RUNTIME_DIR/flameshot" <<'COMMAND'
#!/bin/sh
[ "$1" = gui ] || exit 1
exec foot -a flameshot -T flameshot sleep 8
COMMAND
chmod +x "$XDG_RUNTIME_DIR/flameshot"
export PATH="$XDG_RUNTIME_DIR:$PATH"
configure premium true
start_compositor
check_profile() {
  [[ -z $(hyprctl configerrors) ]]
  [[ $(hyprctl -j getoption decoration:blur:enabled | jq .bool) == "$1" ]]
  [[ $(hyprctl -j getoption decoration:rounding | jq .int) == "$2" ]]
  if [[ $1 == true ]]; then
    [[ $(hyprctl -j getoption decoration:blur:passes | jq .int) == "$3" ]]
  fi
}
check_profile true 20 3
hyprctl -j binds | jq -e '[.[] | select(.modmask == 72 and .key == "X")] | length == 1' >/dev/null
[[ $(hyprctl -j getoption decoration:shadow:range | jq .int) == 16 ]]
[[ $(hyprctl -j getoption general:border_size | jq .int) == 1 ]]
[[ $(hyprctl -j getoption general:resize_on_border | jq .bool) == true ]]
[[ $(hyprctl -j getoption general:extend_border_grab_area | jq .int) -gt 0 ]]
for title in Configuration flameshot; do
  if [[ $title = flameshot ]] && command -v wtype >/dev/null; then
    wtype -M logo -M alt -k x -m alt -m logo
  else
    foot -a flameshot -T "$title" sleep 8 >"$XDG_RUNTIME_DIR/foot.log" 2>&1 &
  fi
  for i in {1..50}; do
    if hyprctl clients -j | jq -e --arg title "$title" 'any(.[]; .initialTitle==$title)' >/dev/null; then break; fi
    sleep .05
  done
done
sleep .25
hyprctl -j activewindow | jq -e '.initialTitle=="flameshot" and .fullscreen==2' >/dev/null
hyprctl clients -j | jq -e 'any(.[]; .initialTitle=="Configuration" and .fullscreen==0)
  and any(.[]; .initialTitle=="flameshot" and .fullscreen==2)' >/dev/null
# Si el usuario cambia de ventana después de la apertura, respetar el cambio.
foot -a flameshot -T flameshot sleep 8 >"$XDG_RUNTIME_DIR/second.log" 2>&1 &
sleep .35
hyprctl -j clients | jq -e '[.[] | select(.initialTitle=="flameshot")] | length==2' >/dev/null
hyprctl -j activewindow | jq -e '.initialTitle=="Configuration"' >/dev/null
for profile in balanced efficient premium; do
  animations=true
  if [[ $profile == premium ]]; then animations=false; fi
  configure "$profile" "$animations"
  hyprctl reload >/dev/null
  sleep .3
  case "$profile" in
    balanced) check_profile true 17 2 ;;
    efficient) check_profile false 12 ;;
    premium) check_profile false 20 ;;
  esac
done

# Una regla general de transparencia debe respetar las excepciones de Spaces.
for app in omaview folio-preview google-chrome foot folio org.gnome.Nautilus; do
  foot -a "$app" sleep 8 >"$XDG_RUNTIME_DIR/$app.log" 2>&1 &
  for i in {1..50}; do
    if hyprctl clients -j | jq -e --arg app "$app" 'any(.[]; .class==$app)' >/dev/null; then break; fi
    sleep .05
  done
  for prop in opacity opacity_inactive opacity_fullscreen; do
    expected=1
    case "$app" in
      foot) if [[ $prop != opacity_fullscreen ]]; then expected=0.97; fi ;;
      folio|org.gnome.Nautilus) if [[ $prop != opacity_fullscreen ]]; then expected=0.95; fi ;;
    esac
    [[ $(hyprctl getprop "class:^$app$" "$prop") == "$expected" ]]
  done
done
[[ $(hyprctl getprop class:^omaview$ force_rgbx) == true ]]
[[ $(hyprctl getprop class:^folio-preview$ force_rgbx) == true ]]

# El desenfoque de Folio oculta el texto detrás del panel incluso al 95 %.
[[ $(hyprctl getprop class:^folio$ no_blur) == true ]]
[[ $(hyprctl getprop class:^foot$ no_blur) == false ]]

# Recalcular las reglas con las ventanas ya abiertas y cambiar el foco.
hyprctl reload >/dev/null
sleep .3
for app in foot folio foot google-chrome; do
  hyprctl dispatch "hl.dsp.focus({ window = 'class:^$app$' })" >/dev/null
  for i in {1..8}; do
    [[ $(hyprctl getprop 'class:^foot$' opacity) == 0.97 ]]
    [[ $(hyprctl getprop 'class:^foot$' opacity_inactive) == 0.97 ]]
    sleep .02
  done
done

# Comprobar una apertura real después de que Omarchy añada la etiqueta
# del escritorio flotante. No recargar entre la apertura y la medición.
if command -v folio >/dev/null; then
  cat >"$XDG_RUNTIME_DIR/hyprland.lua" <<LUA
dofile("/usr/share/omarchy/default/hypr/bootstrap.lua")
require("default.hypr.helpers")
require("default.hypr.looknfeel")
require("default.hypr.windows")
assert(loadfile("$PWD/hypr/glass.lua"))("premium")
require("default.hypr.workspace-modes")
o.workspace_mode({ default = "floating" })
o.window("folio", { float = true, size = {816, 470}, center = true })
LUA
  hyprctl reload >/dev/null
  sleep .3
  folio "$HOME" >"$XDG_RUNTIME_DIR/folio-real.log" 2>&1 &
  folio_pid=$!
  folio_floating() {
    hyprctl clients -j | jq -e --argjson pid "$folio_pid" \
      'any(.[]; .pid==$pid and (.tags | index("omarchy-floating-workspace")))' >/dev/null
  }
  for i in {1..60}; do
    if folio_floating; then break; fi
    sleep .05
  done
  folio_floating
  [[ -z $(hyprctl configerrors) ]]
  [[ $(hyprctl getprop "pid:$folio_pid" opacity) == 0.95 ]]
  [[ $(hyprctl getprop "pid:$folio_pid" no_blur) == true ]]
fi
