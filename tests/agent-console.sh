#!/usr/bin/env bash
set -euo pipefail
if [[ ${SPACES_TEST_SESSION:-} != private ]]; then
  exec bash "$(dirname "$0")/../extras/test-session/run.sh" bash "$0"
fi
cd "$(dirname "$0")/.."
source tests/headless-parent.sh
bash extras/quake/build.sh
export OMARCHY_PATH=/usr/share/omarchy QT_QUICK_BACKEND=software
cat > "$XDG_RUNTIME_DIR/hyprland.lua" <<LUA
hl.monitor({output="",mode="1280x800@60",position="0x0",scale=1})
dofile("/usr/share/omarchy/default/hypr/bootstrap.lua")
require("default.hypr.helpers")
require("default.hypr.looknfeel")
require("default.hypr.qconsole")
require("default.hypr.apps.terminals")
assert(loadfile("$PWD/hypr/glass.lua"))("premium")
assert(loadfile("$PWD/hypr/workspace-policy.lua"))(true)
o.bind("SUPER + code:49", "Quake", hl.dsp.workspace.toggle_special("qconsole"))
dofile("$PWD/hypr/agent-console.lua")
LUA
# Usar los lanzadores de Omarchy y Foot sin salir al systemd del usuario.
echo foot.desktop > "$XDG_CONFIG_HOME/xdg-terminals.list"
cat > "$XDG_RUNTIME_DIR/uwsm-app" <<'COMMAND'
#!/bin/bash
set -eu
while [[ $1 != -- ]]; do shift; done
shift
sleep .35
exec "$@" >> "$XDG_RUNTIME_DIR/terminal.log" 2>&1
COMMAND
# Solo sustituir los ejecutables externos para no iniciar sesiones reales.
for agent in codex claude; do
  cat > "$XDG_RUNTIME_DIR/$agent" <<'COMMAND'
#!/bin/bash
set -eu
[[ -z ${BASH_ENV:-} ]] || exit 1
echo "${0##*/} $(tty)" >> "$XDG_RUNTIME_DIR/agents"
if [[ ${!#} == *omarchy-diagnose-crash* ]]; then
  printf "%s" "${!#}" > "$XDG_RUNTIME_DIR/${0##*/}.prompt"
  read -r -t 10 confirmation
  exit 0
fi
exec sleep 30
COMMAND
  chmod +x "$XDG_RUNTIME_DIR/$agent"
done
chmod +x "$XDG_RUNTIME_DIR/uwsm-app"
export PATH="$XDG_RUNTIME_DIR:$PATH"
start_compositor
[[ -z $(hyprctl configerrors) ]]
wtype -s 40000 &
await_state() {
  for attempt in {1..80}; do
    if "$@"; then return; fi
    sleep .05
  done
  echo "La consola no alcanzó el estado esperado ($*)" >&2
  cat "$XDG_RUNTIME_DIR/terminal.log" >&2 || true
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
terminal() {
  hyprctl -j clients | jq -er '[.[] | select(.workspace.name == "special:qconsole")] |
    select(length == 1) | .[0].address'
}
quake_panel() {
  hyprctl -j clients | jq -e '.[] | select(.workspace.name=="special:qconsole") |
    .floating == false and .at == [240,0] and .size == [800,400]' >/dev/null
}
selector() {
  local terminal_pid child
  terminal_pid=$(hyprctl -j clients | jq -er '.[]|select(.workspace.name=="special:qconsole")|.pid') || return 1
  child=$(pgrep -P "$terminal_pid" -x bash) || return 1
  readlink "/proc/$child/fd/0"
}
toggle
toggle
await_state terminal
sleep .4
console ""
hyprctl dispatch 'o.spaces_console'
await_state console special:qconsole
await_state selector
sleep .2
wtype -k Escape
await_state console ""
[[ ! -e $XDG_RUNTIME_DIR/agents ]]
# Si sale del escritorio y vuelve antes de mapear la terminal, dejarla oculta.
toggle
hyprctl dispatch 'hl.dsp.focus({ workspace = "2" })'
hyprctl dispatch 'hl.dsp.focus({ workspace = "1" })'
await_state selector
sleep .4
console ""
toggle
await_state console special:qconsole
wtype -M ctrl -k c -m ctrl
await_state console ""
[[ ! -e $XDG_RUNTIME_DIR/agents ]]
# Cambiar el foco entre ventanas existentes también cancela la apertura tardía.
focused() { hyprctl -j activewindow | jq -e --arg app "$1" '.class == $app' >/dev/null; }
for app in destino origen; do
  foot --app-id="$app" sleep 30 >>"$XDG_RUNTIME_DIR/terminal.log" 2>&1 &
  await_state focused "$app"
done
toggle
hyprctl dispatch 'hl.dsp.focus({ window = "class:^destino$" })'
await_state focused destino
await_state selector
sleep .4
console ""
focused destino
toggle
await_state console special:qconsole
wtype -k Escape
await_state console ""
for app in destino origen; do
  hyprctl dispatch "hl.dsp.window.close({ window = 'class:^$app$' })"
done
touch "$XDG_RUNTIME_DIR/agents"
for agent in codex claude; do
  if [[ $agent == claude ]]; then
    echo "hl.config({ animations = { enabled = false } })" >> "$XDG_RUNTIME_DIR/hyprland.lua"
    hyprctl reload
    await_state animations_off
  fi
  toggle
  await_state console special:qconsole
  await_state selector
  original=$(terminal)
  await_state quake_panel
  device=$(selector)
  menu 0
  sleep .5
  grim -g "240,0 800x400" "$XDG_RUNTIME_DIR/panel.png"
  # El borde superior debe tener el mismo fondo en ambos extremos y en el centro.
  if [[ -f $XDG_CACHE_HOME/omarchy-spaces/quake/corners.so ]]; then
    [[ $(magick "$XDG_RUNTIME_DIR/panel.png" -format "%[fx:p{1,1}==p{400,1} && p{798,1}==p{400,1}]" info:) == 1 ]]
    # Comprobar que la franja no oculte el cuerpo ni rellene la curva inferior.
    [[ $(magick "$XDG_RUNTIME_DIR/panel.png" -format "%[fx:p{400,1}==p{400,200} && p{400,200}==p{400,398} && p{1,398}!=p{400,398} && p{798,398}!=p{400,398}]" info:) == 1 ]]
  fi
  if [[ $agent == claude ]]; then wtype -k Down; fi
  wtype -k Return
  await_state grep -Fxq "$agent $device" "$XDG_RUNTIME_DIR/agents"
  [[ $(terminal) == "$original" ]]
  quake_panel
  toggle
  await_state console ""
  toggle
  await_state console special:qconsole
  sleep .4
  [[ $(hyprctl -j activewindow | jq -r .address) == "$original" ]]
  hyprctl dispatch 'hl.dsp.window.close()'
  await_state console ""
done
diff -u <(printf '%s\n' codex claude) <(cut -d' ' -f1 "$XDG_RUNTIME_DIR/agents")

# Los avisos deben elegir el agente en su propia terminal. Capturar el argv
# que Omarchy entrega al bus y reproducir el clic sin publicar notificaciones.
cat > "$XDG_RUNTIME_DIR/busctl" <<'COMMAND'
#!/bin/bash
while (( $# )); do
  if [[ $1 == omarchy-exec-argv ]]; then
    printf '%s' "$3" > "$XDG_RUNTIME_DIR/click.json"
    exit 0
  fi
  shift
done
COMMAND
chmod +x "$XDG_RUNTIME_DIR/busctl"
source "$PWD/extras/test-session/crash-watch.bash"
omarchy-notification-send "Memoria" "Sin diagnóstico"
[[ ! -f $XDG_RUNTIME_DIR/click.json ]]
omarchy-notification-send "Otro aviso" --exec ejemplo "dos palabras"
jq -e '. == ["ejemplo","dos palabras"]' "$XDG_RUNTIME_DIR/click.json" >/dev/null
name='WPEWebProcess $(touch inesperado)'
omarchy-notification-send "Proceso" "Diagnóstico" --exec omarchy-agent-crash 99999999 "$name" "/ruta con espacio/$name" SIGSEGV
mapfile -d '' -t click < <(jq -j '.[] | ., "\u0000"' "$XDG_RUNTIME_DIR/click.json")
diagnosis_open() { hyprctl -j clients | jq -e 'any(.[]; .title=="Diagnóstico")' >/dev/null; }
diagnosis_closed() { hyprctl -j clients | jq -e 'all(.[]; .title!="Diagnóstico")' >/dev/null; }
for agent in cancelar codex claude; do
  "${click[@]}" &
  launcher=$!
  await_state diagnosis_open
  sleep .3
  console ""
  if [[ $agent == cancelar ]]; then
    wtype -k Escape
    await_state diagnosis_closed
    wait "$launcher" || [[ $? == 130 || $? == 129 ]]
    [[ ! -f $XDG_RUNTIME_DIR/claude.prompt && ! -f $XDG_RUNTIME_DIR/codex.prompt ]]
    continue
  fi
  if [[ $agent == claude ]]; then wtype -k Down; fi
  wtype -k Return
  prompt="$XDG_RUNTIME_DIR/$agent.prompt"
  await_state test -s "$prompt"
  for fact in 99999999 "/ruta con espacio/$name" SIGSEGV omarchy-diagnose-crash; do
    grep -Fq -- "$fact" "$prompt"
  done
  wtype -k Return
  await_state diagnosis_closed
  wait "$launcher"
done
[[ ! -e inesperado ]]
diff -u <(printf '%s\n' codex claude codex claude) <(cut -d' ' -f1 "$XDG_RUNTIME_DIR/agents")
