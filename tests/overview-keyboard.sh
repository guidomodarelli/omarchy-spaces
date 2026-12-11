#!/bin/bash
# Prueba interactiva en Omarchy con dos escritorios existentes en el monitor.
set -euo pipefail
overview() { omarchy-shell gmodarelli.spaces "$1"; }
wait_for_state() {
  local state
  for ((i=0; i<60; i++)); do
    state=$(overview status)
    if jq -e "$1" <<<"$state" >/dev/null; then return 0; fi
    sleep 0.05
  done
  echo "Mission Control esperaba $1 y obtuvo $(jq -c '{opened, workspace, reveal}' <<<"$state")" >&2
  return 1
}
focus_workspace() { hyprctl dispatch "hl.dsp.focus({ workspace = \"$1\" })" >/dev/null; }
initial=$(overview status)
origin=$(jq -er 'select(.opened == false and .workspace > 0) | .workspace' <<<"$initial")
destination=$(jq -er 'first(.spaces[] | select(.current == false and .isNew == false) | .id)' <<<"$initial")
restore() {
  if overview status | jq -e '.opened and (.closing | not)' >/dev/null; then overview missionControl; fi
  focus_workspace "$origin"
}
trap restore EXIT
wait_for_windows() {
  local expected_count
  expected_count=$(hyprctl clients -j | jq --argjson desktop "$1" '[.[] | select(.mapped and .workspace.id == $desktop)] | length')
  wait_for_state ".workspace == $1 and .windows == $expected_count and (.windowWorkspaces | all(. == $1))"
}
for key in Escape Return; do
  overview missionControl
  wait_for_state ".opened and .reveal == 1 and .workspace == $origin"
  wait_for_windows "$origin"
  focus_workspace "$destination"
  wait_for_state ".opened and .workspace == $destination"
  wait_for_windows "$destination"
  wtype -k "$key"
  expected=$origin
  if [[ $key == Return ]]; then expected=$destination; fi
  wait_for_state ".opened == false and .workspace == $expected"
done
