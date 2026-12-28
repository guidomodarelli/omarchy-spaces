#!/usr/bin/env bash
# Verificar el destino real del puntero sin depender del tema de cursores.
set -euo pipefail
if [[ ${SPACES_DESKTOP:-} != ready ]]; then
  exec bash "$(dirname "$0")/desktop-session.sh" "$0" "$@"
fi
hyprctl -j getoption input:follow_mouse | jq -e '.int == 0' >/dev/null
hyprctl -j getoption input:resolve_binds_by_sym | jq -e '.bool' >/dev/null
hyprctl -j plugins list | jq -e 'any(.name == "spaces-drag")' >/dev/null
hyprctl -j activeworkspace | jq -e '.windows == 0' >/dev/null
temporary=$(mktemp -d)
cleanup() {
  jobs -p | xargs -r kill 2>/dev/null || true
  wait || true
  rm -rf -- "$temporary"
}
trap cleanup EXIT
c++ -std=c++20 -Wall -Wextra -Werror "$(dirname "$0")/cursor-window.cpp" -o "$temporary/window" $(pkg-config --cflags --libs Qt6Gui)
workspace=$(hyprctl -j activeworkspace | jq -er .id)
launch() {
  local title pid address
  WAYLAND_DEBUG=client QT_QPA_PLATFORM=wayland "$temporary/window" "$@" >"$temporary/events" 2>&1 &
  pid=$!
  for title in "$@"; do
    for attempt in {1..50}; do
      address=$(hyprctl -j clients | jq -r --argjson pid "$pid" --arg title "$title" \
        '.[] | select(.pid == $pid and .title == $title) | .address')
      if [[ -n $address ]]; then break; fi
      sleep .04
    done
    [[ -n $address ]] || { echo "No apareció la ventana de prueba $title." >&2; exit 1; }
    hyprctl dispatch "hl.dsp.window.float({window=\"address:$address\",action=\"on\"})" >/dev/null
    hyprctl dispatch "hl.dsp.focus({window=\"address:$address\"})" >/dev/null
  done
  mv "$temporary/events" "$temporary/$pid"
}
cursor() {
  hyprctl dispatch "hl.dsp.cursor.move({x=$1,y=$2})" >/dev/null
  sleep .12
}
arrange() {
  # Evitar que el puntero elija una zona al aparecer el selector.
  local x y
  read -r x y < <(hyprctl -j activewindow | jq -r '[.at[0]+20, .at[1]+(.size[1]*0.75|floor)] | @tsv')
  cursor "$x" "$y"
  wtype -M logo -P Super_L -s 40 -k z -s 40 -p Super_L -m logo
  sleep .35
  wtype "$@"
  sleep .65
  hyprctl -j layers | jq -e 'any(.. | objects; .namespace == "omarchy-spaces-divider")' >/dev/null
}
columns() {
  hyprctl -j clients | jq -ce --argjson workspace "$workspace" --argjson count "$1" '
    [.[] | select(.workspace.id == $workspace)] | sort_by(.at[0]) |
    select(length == $count and .[-1].focusHistoryID == 0 and .[0].at[0] < .[1].at[0])'
}
expect_entry() {
  local log=$1 offset=$2
  if ! tail -n "+$((offset+1))" "$log" | grep -Eq 'wl_pointer[^.]*\.enter\('; then
    echo "El puntero no llegó a la ventana esperada al salir del separador." >&2
    exit 1
  fi
  [[ $(hyprctl -j activewindow | jq -er .address) == "$focused" ]]
}

# Dos ventanas del mismo cliente y una tercera de otro proceso. El foco
# corresponde a cada ventana, aunque las dos primeras compartan conexión.
launch Notas Editor
arrange -k Right -s 60 -k Return -s 350 -k Return
pair=$(columns 2)
destination="$temporary/$(jq -er '.[0].pid' <<<"$pair")"
focused=$(jq -er '.[1].address' <<<"$pair")
read -r left divider right y < <(jq -r '[
  .[0].at[0] + .[0].size[0]/2, (.[0].at[0]+.[0].size[0]+.[1].at[0])/2,
  .[1].at[0] + .[1].size[0]/2, .[0].at[1] + .[0].size[1]/2
] | map(floor) | @tsv' <<<"$pair")

# Probar un salto directo y un paso justo fuera de la zona de 12 px.
# Con márgenes grandes el puntero cruza un hueco antes de tocar la ventana.
for step in 0 7; do
  cursor "$right" "$y"
  cursor "$divider" "$y"
  offset=$(wc -l < "$destination")
  if (( step )); then cursor "$((divider-step))" "$y"; fi
  cursor "$left" "$y"
  expect_entry "$destination" "$offset"
done

# De derecha a izquierda, evitar el segundo tirador. La rueda debe poder
# llegar al último cliente aunque el teclado siga en la columna derecha.
launch Agenda
arrange -k Tab -k Tab -k Tab -s 60 -k Return -s 350 -k Return -s 350 -k Return
trio=$(columns 3)
focused=$(jq -er '.[2].address' <<<"$trio")
destination="$temporary/$(jq -er '.[0].pid' <<<"$trio")"
middle="$temporary/$(jq -er '.[1].pid' <<<"$trio")"
read -r left center divider right y child_x child_y < <(jq -r '[
  .[0].at[0] + .[0].size[0]/2, .[1].at[0] + .[1].size[0]/2,
  (.[1].at[0]+.[1].size[0]+.[2].at[0])/2, .[2].at[0] + .[2].size[0]/2,
  .[0].at[1] + .[0].size[1]/2, .[1].at[0] + 80, .[1].at[1] + 60
] | map(floor) | @tsv' <<<"$trio")
cursor "$right" "$y"
cursor "$divider" "$y"
offset=$(wc -l < "$middle")
cursor "$center" "$y"
expect_entry "$middle" "$offset"
offset=$(wc -l < "$middle")
cursor "$child_x" "$child_y"
expect_entry "$middle" "$offset"
offset=$(wc -l < "$destination")
cursor "$left" "$child_y"
expect_entry "$destination" "$offset"
