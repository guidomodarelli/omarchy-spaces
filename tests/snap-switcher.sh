#!/usr/bin/env bash
# Un grupo de ventanas en el selector de Super + Tab.
set -euo pipefail
if [[ ${SPACES_DESKTOP:-} != ready ]]; then
  exec bash "$(dirname "$0")/desktop-session.sh" --windows 2 "$0" "$@"
fi
hyprctl -j getoption input:resolve_binds_by_sym | jq -e '.bool' >/dev/null
workspace=$(omarchy-shell gmodarelli.spaces status | jq -er 'select(.opened == false and .windows >= 2) | .workspace')
recent() {
  hyprctl -j clients | jq -cer --argjson workspace "$workspace" '
    [.[] | select(.workspace.id == $workspace and .mapped and (.hidden | not))]
    | sort_by(.focusHistoryID) | .[1].address'
}
wait_for_panel() {
  for attempt in {1..60}; do
    if hyprctl -j layers | jq -e --argjson present "$1" '
      any(.. | objects; .namespace == "omarchy-spaces-snap") == $present' >/dev/null; then return; fi
    sleep .03
  done
  echo "El selector del escritorio $workspace no alcanzó la visibilidad esperada ($1)" >&2
  exit 1
}

target=$(recent)
wtype -M logo -P Super_L -s 40 -k z -s 40 -p Super_L -m logo
wait_for_panel true
wtype -M alt -P Alt_L -s 40 -k Tab -s 40 -p Alt_L -m alt
wait_for_panel false
sleep .6
actual=$(hyprctl -j activewindow | jq -er .address)
if [[ $actual != "$target" ]]; then
  echo "Alt + Tab dejó el foco en $actual y se esperaba $target" >&2
  exit 1
fi
