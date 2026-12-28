#!/bin/bash
# Manejo de la vista de tareas con el teclado, con dos escritorios en el monitor.
set -euo pipefail
if [[ ${SPACES_DESKTOP:-} != ready ]]; then
  exec bash "$(dirname "$0")/desktop-session.sh" --windows 2 --other-desktop 2 "$0" "$@"
fi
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
# La primera notificación de escritorio puede preceder a la liberación del
# teclado. Comprobar de nuevo después del último reintento de foco.
check_closed_workspace() {
  local expected=$1
  wait_for_state ".opened == false and .workspace == $expected"
  sleep 0.6
  overview status | jq -e ".opened == false and .workspace == $expected" >/dev/null
  [[ $(hyprctl -j activeworkspace | jq -r .id) == "$expected" ]]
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
  check_closed_workspace "$expected"
done

# Escape vuelve al origen con el mismo zoom que un clic en su miniatura.
# Enviar el evento que produce el touchpad mientras todavía se está cerrando.
focus_workspace "$origin"
wait_for_state ".opened == false and .workspace == $origin"
overview missionControl
wait_for_state ".opened and .reveal == 1 and .spacesReveal == 1 and .workspace == $origin"
focus_workspace "$destination"
wait_for_state ".opened and .workspace == $destination"
wtype -k Escape
wait_for_state '.closing or (.opened | not)'
for phase in 'start 0.05' 'update 0.6' 'finish 0.8'; do
  hyprctl dispatch "hl.dsp.event(\"omarchy-spaces-overview up $phase\")" >/dev/null
done
reopened=".opened and (.closing | not) and .workspace == $origin and .reveal == 1 and .source == \"touchpad\""
wait_for_state "$reopened"
wait_for_windows "$origin"
# También debe seguir abierta cuando habría terminado el cierre anterior.
sleep 1
overview status | jq -e "$reopened" >/dev/null
wtype -k Escape
wait_for_state ".opened == false and .workspace == $origin"

# Cerrar hacia abajo conserva el escritorio al que se navegó. Al soltar
# el teclado exclusivo Hyprland puede reenfocar la ventana de origen.
overview missionControl
wait_for_state ".opened and .reveal == 1 and .workspace == $origin"
focus_workspace "$destination"
wait_for_state ".opened and .workspace == $destination"
for phase in 'start 0.1' 'update 0.7' 'finish 0.9'; do
  hyprctl dispatch "hl.dsp.event(\"omarchy-spaces-overview down $phase\")" >/dev/null
done
check_closed_workspace "$destination"
