#!/usr/bin/env bash
# En Hyprland de prueba, con una ventana flotante con barra de título.
set -euo pipefail
if [[ ${SPACES_DESKTOP:-} != ready ]]; then
  exec bash "$(dirname "$0")/desktop-session.sh" --windows 1 "$0" "$@"
fi
geometry() { hyprctl -j activewindow | jq -ce '[.address,.at,.size]'; }
frame() {
  for property in border_size rounding no_shadow; do
    hyprctl getprop active "$property"
  done
}
toggle() { wtype -M logo -M alt -k f -m alt -m logo; }
reserved_top() { hyprctl -j monitors | jq -er '.[] | select(.focused) | .reserved[1]'; }
expect_maximized() {
  [[ $(frame) == $'0\n0\ntrue' ]]
  hyprctl -j monitors | jq -e --argjson actual "$(geometry)" --argjson titlebar "$titlebar" '
    .[] | select(.focused) | .reserved as [$left,$top,$right,$bottom] |
    (if .transform % 2 == 1 then [.height,.width] else [.width,.height] end) as [$width,$height] |
    $actual[1] == [.x+$left, .y+$top+$titlebar] and
    $actual[2] == [(($width/.scale)|floor)-$left-$right, (($height/.scale)|floor)-$top-$bottom-$titlebar]
  ' >/dev/null
}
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
expect_maximized

# La barra puede salir y volver sin que Hyprland recargue la configuración.
top=$(reserved_top)
panel=$(mktemp --suffix=.qml)
cleanup() {
  if [[ -n ${panel_pid:-} ]]; then
    kill "$panel_pid" 2>/dev/null || true
    wait "$panel_pid" || true
  fi
  rm -f -- "$panel"
}
trap cleanup EXIT
cat > "$panel" <<'QML'
import Quickshell
PanelWindow {
  anchors { top: true; left: true; right: true }
  implicitHeight: 32
  exclusiveZone: 32
}
QML
qs -p "$panel" >/dev/null &
panel_pid=$!
for attempt in {1..60}; do
  [[ $(reserved_top) != "$top" ]] && break
  sleep .05
done
[[ $(reserved_top) == "$((top+32))" ]]
sleep .5
expect_maximized
kill "$panel_pid"
wait "$panel_pid" || true
panel_pid=
sleep .5
[[ $(reserved_top) == "$top" ]]
expect_maximized
toggle
sleep .5
[[ $(geometry) == "$before" && $(frame) == "$original" ]]
