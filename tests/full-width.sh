#!/usr/bin/env bash
# En Hyprland de prueba, con una ventana flotante con barra de título.
set -euo pipefail
geometry() { hyprctl -j activewindow | jq -ce '[.address,.at,.size]'; }
frame() {
  for property in border_size rounding no_shadow; do
    hyprctl getprop active "$property"
  done
}
toggle() { wtype -M logo -M alt -k f -m alt -m logo; }
before=$(geometry)
original=$(frame)
titlebar=$(hyprctl -j getoption plugin:hyprbars:bar_height | jq -er .int)
hyprctl -j activewindow | jq -e '.floating and .fullscreen == 0 and (.tags|index("omarchy-titlebar*"))' >/dev/null
toggle
sleep .5
# El cambio de tema recarga Hyprland y debe conservar la geometría anterior.
hyprctl reload >/dev/null
sleep .4
[[ -z $(hyprctl configerrors) ]]
[[ $(frame) == $'0\n0\ntrue' ]]
hyprctl -j monitors | jq -e --argjson actual "$(geometry)" --argjson titlebar "$titlebar" '
  .[] | select(.focused) | .reserved as [$left,$top,$right,$bottom] |
  (if .transform % 2 == 1 then [.height,.width] else [.width,.height] end) as [$width,$height] |
  $actual[1] == [.x+$left, .y+$top+$titlebar] and
  $actual[2] == [(($width/.scale)|floor)-$left-$right, (($height/.scale)|floor)-$top-$bottom-$titlebar]
' >/dev/null
toggle
sleep .5
[[ $(geometry) == "$before" && $(frame) == "$original" ]]
