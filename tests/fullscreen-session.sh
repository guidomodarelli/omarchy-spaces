#!/usr/bin/env bash
# Verificar los píxeles y el foco por separado en un compositor privado.
set -euo pipefail
if [[ ${SPACES_TEST_SESSION:-} != private ]]; then
  exec bash "$(dirname "$0")/../extras/test-session/run.sh" bash "$0"
fi
cd "$(dirname "$0")/.."
source tests/headless-parent.sh
cat > "$XDG_RUNTIME_DIR/hyprland.lua" <<LUA
hl.monitor({ output = "", mode = "1100x720@60", position = "0x0", scale = 1 })
hl.config({ animations = { enabled = ${ANIMATIONS:-false} }, input = { follow_mouse = 0 } })
hl.window_rule({ match = { class = "^(video|other|third)$" }, float = true, size = {600,400}, center = true })
dofile("$PWD/hypr/fullscreen-focus.lua")
LUA
start_compositor
[[ -z $(hyprctl configerrors) ]]
check_front() {
  local pixel
  for attempt in {1..40}; do
    if hyprctl -j activewindow | jq -e --arg name "$1" '.class == $name and .fullscreen == (if $name=="video" then 2 else 0 end)' >/dev/null; then
      pixel=$(grim - | magick - -format '%[hex:p{500,300}]' info:)
      [[ $pixel == "$2"* ]] && return 0
    fi
    sleep .05
  done
  echo "Se esperaba $1 delante ($2), se obtuvo ${pixel:-otro foco}" >&2
  return 1
}
open_window() {
  foot -a "$1" -o "colors-dark.background=$2" sleep 30 >>"$XDG_RUNTIME_DIR/foot.log" 2>&1 &
}
focus_window() {
  hyprctl dispatch "hl.dsp.focus({window='class:^$1$'})" >/dev/null
}
open_window video FF0000
for attempt in {1..50}; do
  if hyprctl -j activewindow | jq -e '.class=="video"' >/dev/null; then break; fi
  sleep .05
done
hyprctl dispatch 'hl.dsp.window.fullscreen({mode="fullscreen"})'
check_front video FF0000
open_window other 00FF00
check_front other 00FF00
open_window third 0000FF
check_front third 0000FF
focus_window video
check_front video FF0000
focus_window other
check_front other 00FF00
# Al volver a mostrar dos flotantes, las dos deben preceder al video
# en la búsqueda del destino del clic, incluso la que perdió el foco.
focus_window third
check_front third 0000FF
hyprctl -j clients | jq -e '
  map(.class) as $order |
  ($order | index("video")) < ($order | index("other")) and
  ($order | index("other")) < ($order | index("third"))' >/dev/null
focus_window video
focus_window third
sleep .4
check_front third 0000FF
focus_window video
check_front video FF0000
# Una ventana fijada conserva su lugar aunque se seleccione el video.
focus_window other
check_front other 00FF00
hyprctl dispatch 'hl.dsp.window.pin({})'
focus_window video
sleep .4
hyprctl -j activewindow | jq -e '.class=="video" and .fullscreen==2' >/dev/null
hyprctl -j clients | jq -e 'any(.[]; .class=="other" and .pinned and .visible)' >/dev/null
[[ $(grim - | magick - -format '%[hex:p{500,300}]' info:) == 00FF00* ]]
