#!/usr/bin/env bash
# Mide cuadro por cuadro cada animación con muchas ventanas y escritorios.
# Falla si dibujar un cuadro se lleva buena parte de los 16 ms disponibles.
# Uso: animation-timing.sh [escritorios] [ventanas por escritorio]
set -euo pipefail
if [[ ${SPACES_DESKTOP:-} != ready ]]; then
  SPACES_TIMING=1 exec bash "$(dirname "$0")/desktop-session.sh" --windows 40 "$0" "$@"
fi
desktops=${1:-8} per_desktop=${2:-6}
log="$XDG_RUNTIME_DIR/shell.log" marks="$XDG_RUNTIME_DIR/marks"
dispatch() { hyprctl dispatch "$1" >/dev/null; }
swipe() { dispatch "hl.dsp.event(\"omarchy-spaces-overview $1 $2 $3\")"; }
mark() { echo "$(wc -l <"$log") $1" >>"$marks"; }
expect() {
  omarchy-shell gmodarelli.spaces status | jq -e "$1" >/dev/null ||
    { echo "La vista no llegó al estado esperado: $1" >&2; exit 1; }
}
neighbour() { wtype -M logo -M ctrl -k "$1" -m ctrl -m logo; }

for ((desktop = 2; desktop <= desktops; desktop++)); do
  dispatch "hl.dsp.focus({ workspace = \"$desktop\" })"
  for ((window = 0; window < per_desktop; window++)); do
    foot -o colors-dark.background=404060 sleep 600 >/dev/null 2>&1 &
  done
  for attempt in {1..100}; do
    count=$(hyprctl -j clients | jq --argjson desktop "$desktop" '[.[] | select(.workspace.id == $desktop)] | length')
    ((count < per_desktop)) || break
    sleep .05
  done
done
dispatch 'hl.dsp.focus({ workspace = "1" })'
sleep 1.2

mark abrir-con-el-dedo
swipe up start 0
for step in {1..40}; do
  swipe up update "$(awk "BEGIN { print $step / 40 }")"
  sleep .012
done
swipe up finish 1
sleep 1
expect '.opened and .reveal == 1'
mark agrandar-la-barra
swipe up start 0
swipe up finish 1
sleep 1
expect '.spacesReveal == 1'
mark cambiar-en-la-vista
neighbour Right
sleep 1.1
expect '.workspace == 2 and .switchProgress == 1'
mark entrar-al-escritorio
wtype -k Return
sleep 1.4
expect '.opened == false'
mark deslizar
neighbour Left
sleep 1.3
mark abrir-de-una
dispatch 'hl.dsp.event("omarchy-spaces-switcher mission-control")'
sleep 1.1
expect '.opened and .reveal == 1'
mark cerrar
wtype -k Escape
sleep 1
expect '.opened == false'
mark alt-grave
wtype -M alt -k grave -s 500 -k grave -s 400 -m alt
sleep .8
mark fin
python3 tests/animation-timing.py "$log" "$marks"
