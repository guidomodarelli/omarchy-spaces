#!/usr/bin/env bash
set -euo pipefail
if [[ ${SPACES_TEST_SESSION:-} != private ]]; then
  exec bash "$(dirname "$0")/../extras/test-session/run.sh" bash "$0"
fi
cd "$(dirname "$0")/.."
source tests/headless-parent.sh
export OMARCHY_PATH=/usr/share/omarchy QT_QUICK_BACKEND=software
cat > "$XDG_RUNTIME_DIR/hyprland.lua" <<LUA
hl.monitor({output="",mode="1280x800@60",position="0x0",scale=1})
dofile("/usr/share/omarchy/default/hypr/bootstrap.lua")
require("default.hypr.helpers")
require("default.hypr.looknfeel")
require("default.hypr.qconsole")
o.bind("SUPER + code:49", "Quake", hl.dsp.workspace.toggle_special("qconsole"))
dofile("$PWD/hypr/agent-console.lua")
LUA
# Probar el menú real con terminales sin cuentas ni conversaciones del usuario.
cat > "$XDG_RUNTIME_DIR/omarchy-agent" <<'COMMAND'
#!/bin/sh
echo "$*" >> "$XDG_RUNTIME_DIR/agents"
sleep .65
exec foot -a "${2:-default}" sleep 30
COMMAND
chmod +x "$XDG_RUNTIME_DIR/omarchy-agent"
export PATH="$XDG_RUNTIME_DIR:$PATH"
start_compositor
[[ -z $(hyprctl configerrors) ]]
# Qt necesita que ya exista un teclado cuando recibe el foco.
wtype -s 40000 &
qs -p "$OMARCHY_PATH/shell/shell.qml" > "$XDG_RUNTIME_DIR/shell.log" 2>&1 &
shell_pid=$!
trap 'stop_process "$shell_pid"; cleanup' EXIT
await_state() {
  for attempt in {1..80}; do
    if "$@"; then return; fi
    sleep .05
  done
  echo "La consola no alcanzó el estado esperado ($*)" >&2
  hyprctl configerrors
  tail "$XDG_RUNTIME_DIR/compositor.log" >&2
  exit 1
}
menu() { hyprctl -j layers | jq -e '[..|objects|select(.namespace=="omarchy-menu")]|length=='"$1" >/dev/null; }
console() { hyprctl -j monitors | jq -e --arg name "$1" '.[0].specialWorkspace.name==$name' >/dev/null; }
animations_off() { hyprctl -j getoption animations:enabled | jq -e ".bool == false" >/dev/null; }
# wtype asigna códigos desde 1. Reservar 40 con liberaciones deja grave en 41 (XKB 49).
toggle() {
  local reserve=()
  for key in {a..z} {0..9} F1 F2 F3 F4; do reserve+=(-p "$key"); done
  wtype "${reserve[@]}" -M logo -k grave -m logo
}
await_state omarchy-shell shell ping 2>/dev/null
sleep 2
toggle
await_state menu 1
sleep .2
wtype -k Escape
await_state menu 0
# Volver a abrir al primer instante en que desaparece la capa.
toggle
await_state menu 1
sleep .2
timeout 5 omarchy-menu-select "Otro menú" Otro &
replacement=$!
sleep .3
wtype -k Escape
wait "$replacement" || [[ $? == 1 ]]
await_state menu 0
await_state console ""
[[ ! -e $XDG_RUNTIME_DIR/agents ]]
touch "$XDG_RUNTIME_DIR/agents"
for agent in codex claude; do
  if [[ $agent == claude ]]; then
    echo "hl.config({ animations = { enabled = false } })" >> "$XDG_RUNTIME_DIR/hyprland.lua"
    hyprctl reload
    await_state animations_off
  fi
  toggle
  await_state menu 1
  sleep .2
  if [[ $agent == claude ]]; then wtype -k Down; fi
  wtype -k Return
  await_state grep -qx -- "--agent $agent" "$XDG_RUNTIME_DIR/agents"
  if [[ $agent == codex ]]; then
    toggle
  else
    hyprctl dispatch 'hl.dsp.focus({ workspace = "2" })'
  fi
  sleep 1
  console ""
  menu 0
  hyprctl dispatch 'o.spaces_console'
  await_state console special:qconsole
  original=$(hyprctl -j clients | jq -er --arg agent "$agent" '.[]|select(.class==$agent)|.address')
  toggle
  await_state console ""
  toggle
  await_state console special:qconsole
  sleep .4
  menu 0
  [[ $(hyprctl -j activewindow | jq -r .address) == "$original" ]]
  hyprctl dispatch 'hl.dsp.window.close()'
  await_state console ""
done
# Una aplicación elegida durante el arranque conserva el foco.
toggle
await_state menu 1
sleep .2
wtype -k Return
second_codex() { [[ $(grep -cx -- "--agent codex" "$XDG_RUNTIME_DIR/agents") == 2 ]]; }
await_state second_codex
foot -a elegida sleep 15 > "$XDG_RUNTIME_DIR/foot.log" 2>&1 &
sleep 1
console ""
[[ $(hyprctl -j activewindow | jq -r .class) == elegida ]]
toggle
await_state console special:qconsole
hyprctl dispatch 'hl.dsp.window.close()'
await_state console ""
# Apertura normal con una sola confirmación.
toggle
await_state menu 1
sleep 1.3
wtype -k Return
await_state console special:qconsole
menu 0
diff -u <(printf '%s\n' '--agent codex' '--agent claude' '--agent codex' '--agent codex') "$XDG_RUNTIME_DIR/agents"
