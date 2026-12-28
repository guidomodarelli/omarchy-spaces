#!/usr/bin/env bash
# Un solo gesto abre la vista con la barra de escritorios plegada, aunque la
# vista anterior se haya cerrado con la barra desplegada.
set -euo pipefail
if [[ ${SPACES_DESKTOP:-} != ready ]]; then
  exec bash "$(dirname "$0")/desktop-session.sh" --windows 2 "$0" "$@"
fi
status() { omarchy-shell gmodarelli.spaces status; }
swipe() { hyprctl dispatch "hl.dsp.event(\"omarchy-spaces-overview $1 $2 $3\")" >/dev/null; }
wait_for_state() {
  local attempt
  for ((attempt = 0; attempt < 60; attempt++)); do
    if status | jq -e "$1" >/dev/null; then return 0; fi
    sleep 0.05
  done
  echo "La vista esperaba $1 y obtuvo $(status | jq -c '{opened, closing, reveal, spacesReveal}')" >&2
  return 1
}
close_with_escape() { wtype -k Escape; }
close_with_swipe() { swipe down start 0; swipe down finish 1; }
# Suelta la vista mientras la barra todavía se está desplegando.
close_midway() { wtype -k Escape; }

# Dejar el puntero abajo: cerca del borde superior también despliega la barra.
hyprctl dispatch 'hl.dsp.cursor.move({ x = 400, y = 500 })' >/dev/null
for close in close_with_escape close_with_swipe close_midway; do
  swipe up start 0
  swipe up finish 1
  wait_for_state '.opened and .reveal == 1 and .spacesReveal == 0'
  swipe up start 0
  swipe up finish 1
  [[ $close == close_midway ]] || wait_for_state '.spacesReveal == 1'
  "$close"
  wait_for_state '.opened == false'
  swipe up start 0
  swipe up update 0.4
  for sample in {1..5}; do
    state=$(status)
    jq -e '.opened and (.spacesExpanded | not) and .spacesReveal == 0' <<<"$state" >/dev/null ||
      { echo "$close: la barra apareció desplegada al reabrir: $(jq -c '{opened, spacesExpanded, spacesReveal}' <<<"$state")" >&2; exit 1; }
  done
  swipe up finish 0
  wait_for_state '.opened == false'
done
# El atajo sí abre con la barra desplegada.
omarchy-shell gmodarelli.spaces missionControl
wait_for_state '.opened and .reveal == 1 and .spacesReveal == 1'
echo "La barra de escritorios empieza plegada en cada gesto"
