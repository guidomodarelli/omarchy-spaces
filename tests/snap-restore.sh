#!/usr/bin/env bash
# En un Hyprland de prueba, con la ventana flotante activa fuera de las
# mitades y el puntero debajo del selector. Mueve y redimensiona esa ventana.
set -euo pipefail
if [[ ${SPACES_DESKTOP:-} != ready ]]; then
  exec bash "$(dirname "$0")/desktop-session.sh" --windows 1 "$0" "$@"
fi
hyprctl -j getoption input:resolve_binds_by_sym | jq -e '.bool' >/dev/null
address=$(hyprctl -j activewindow | jq -er 'select(.floating and .fullscreen == 0 and (.pinned | not)) | .address')
geometry() {
  hyprctl -j clients | jq -ce --arg address "$address" '.[] | select(.address == $address) | [.at, .size]'
}
shortcut() { wtype -M logo -P Super_L -s 40 -k "$1" -s 40 -p Super_L -m logo; }
panel_open() {
  hyprctl -j layers | jq -e 'any(.. | objects; .namespace == "omarchy-spaces-snap")' >/dev/null
}
place() {
  shortcut z
  for attempt in {1..60}; do
    if panel_open; then break; fi
    sleep .03
  done
  panel_open
  wtype -s 60 -k Right "$@" -s 60 -k Return
  sleep .4
  if panel_open; then wtype -k Escape; sleep .15; fi
}
expect_geometry() {
  local actual
  for attempt in {1..60}; do
    actual=$(geometry)
    if [[ $actual == "$1" ]]; then return; fi
    sleep .03
  done
  echo "La ventana $address quedó en $actual y se esperaba $1" >&2
  exit 1
}

place
half=$(geometry)
hyprctl dispatch "hl.dsp.window.resize({window=\"address:$address\",x=-120,y=-150,relative=true})" >/dev/null
hyprctl dispatch "hl.dsp.window.move({window=\"address:$address\",x=80,y=50,relative=true})" >/dev/null
sleep .4
manual=$(geometry)
[[ $manual != "$half" ]]
place
expect_geometry "$half"
shortcut Left
expect_geometry "$manual"

# Alternar entre un tercio y una mitad sin tocar la ventana entre ajustes
# conserva la ubicación manual incluso si el tercio no coincide con una mitad.
place -k Tab -k Tab
[[ $(geometry) != "$half" && $(geometry) != "$manual" ]]
place
expect_geometry "$half"
shortcut Left
expect_geometry "$manual"
