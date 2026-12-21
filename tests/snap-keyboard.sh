#!/usr/bin/env bash
# En una sesión de prueba con ventanas flotantes, como overview-preview.sh.
# El ejercicio mueve dos ventanas del escritorio y las deja en mitades.
set -euo pipefail
overview() { omarchy-shell gmodarelli.spaces status; }
workspace=$(overview | jq -er 'select(.opened == false and .windows >= 2) | .workspace')
hyprctl -j getoption input:resolve_binds_by_sym | jq -e '.bool' >/dev/null
windows() {
  hyprctl -j clients | jq -c --argjson workspace "$workspace" '
    [.[] | select(.workspace.id == $workspace and .mapped and (.hidden | not))
      | {address, at, size, floating, focusHistoryID}] | sort_by(.focusHistoryID)'
}
windows | jq -e 'length >= 2 and all(.floating)' >/dev/null
shortcut() { wtype -M logo -P Super_L -s 40 -k "$1" -s 40 -p Super_L -m logo; }
wait_for_layer() {
  for attempt in {1..60}; do
    if hyprctl -j layers | jq -e --argjson count "$1" '
      [.. | objects | select(.namespace == "omarchy-spaces-snap")] | length == $count' >/dev/null; then return; fi
    sleep .03
  done
  echo "Se esperaban $1 capas del selector en el escritorio $workspace" >&2
  exit 1
}
grid='.opened and .mode == "grid" and .source == "shortcut" and (.closing | not)'
show_grid() {
  shortcut Tab
  for attempt in {1..60}; do
    if overview | jq -e "$grid and .reveal == 1" >/dev/null; then return; fi
    sleep .03
  done
  echo "Super + Tab no abrió la grilla en el escritorio $workspace" >&2
  exit 1
}

# Mantener Super entre la flecha y el atajo siguiente. Separar la ventana
# de la mitad antes de cada caso evita que la flecha restaure su tamaño.
chain_after_left() {
  local address
  address=$(hyprctl -j activewindow | jq -er .address)
  hyprctl dispatch "hl.dsp.window.move({window=\"address:$address\",x=85,y=50,relative=true})" >/dev/null
  wtype -M logo -P Super_L -s 40 -k Left -s 80 "$@" -s 80 -p Super_L -m logo
}
interrupt_suggestion() {
  chain_after_left "$@"
  sleep .65
  if ! overview | jq -e "$grid and .reveal == 1" >/dev/null; then
    echo "Soltar Super después de $* desplazó la grilla del escritorio $workspace" >&2
    exit 1
  fi
  wait_for_layer 0
  wtype -k Escape
  sleep .5
}
interrupt_suggestion -k Tab
interrupt_suggestion -M ctrl -k Up -m ctrl
# Al encadenar dos flechas sí se ofrece completar el cuadrante.
chain_after_left -k Up
wait_for_layer 1
wtype -k Escape
wait_for_layer 0

# La grilla consulta la ventana mientras está fijada. Super + Z debe
# responder al primer toque después de desfijarla, aunque esa consulta sea vieja.
origin=$(hyprctl -j activewindow | jq -er 'select(.pinned == false) | .address')
unpin() { hyprctl dispatch "hl.dsp.window.pin({window=\"address:$origin\",action=\"off\"})" >/dev/null; }
trap unpin EXIT
hyprctl dispatch "hl.dsp.window.pin({window=\"address:$origin\",action=\"on\"})" >/dev/null
hyprctl -j activewindow | jq -e '.pinned' >/dev/null
show_grid
wtype -k Escape
sleep .5
unpin
trap - EXIT
shortcut z
wait_for_layer 1
wtype -k Right -s 60 -k Return
sleep .25
wait_for_layer 1
wtype -k Return
wait_for_layer 0
sleep .35
pair=$(windows | jq -c '.[0:2]')
jq -e '.[0].at[0] > .[1].at[0] and .[0].at[1] == .[1].at[1]' <<<"$pair" >/dev/null
address=$(jq -r '.[1].address' <<<"$pair")
hyprctl dispatch "hl.dsp.window.move({window=\"address:$address\",x=85,y=50,relative=true})" >/dev/null
[[ $(windows | jq -c '.[0:2]') != "$pair" ]]

# Reabrir la grilla mientras se recupera el grupo y comprobar que ni el
# cierre anterior ni un reintento de foco la interrumpan pasado su plazo.
show_grid
wtype -k 1
sleep .06
show_grid
sleep 1.4
overview | jq -e "$grid and .reveal == 1" >/dev/null
[[ $(windows | jq -c '.[0:2]') == "$pair" ]]
wtype -k Escape
sleep .6
overview | jq -e '.opened == false' >/dev/null
[[ $(hyprctl submap) == default ]]

# Pulsar la primera miniatura mientras Esc está cerrando la grilla. El botón
# sigue apretado más tiempo que la animación para comprobar que la interrumpe.
if hyprctl -j getoption animations:enabled | jq -e .bool >/dev/null; then
  hyprctl dispatch "hl.dsp.window.move({window=\"address:$address\",x=85,y=50,relative=true})" >/dev/null
  show_grid
  read -r x y < <(hyprctl -j monitors | jq -er '.[] | select(.focused) | [.x + 200, .y + 110] | @tsv')
  hyprctl dispatch "hl.dsp.cursor.move({x=$x,y=$y})" >/dev/null
  wtype -k Escape
  overview | jq -e '.opened and .closing' >/dev/null
  for state in down up; do
    hyprctl dispatch "hl.dsp.send_key_state({mods=\"\",key=\"mouse:272\",state=\"$state\"})" >/dev/null
    # El movimiento entrega el cuadro del puntero que contiene el botón.
    x=$((x + 1))
    hyprctl dispatch "hl.dsp.cursor.move({x=$x,y=$y})" >/dev/null
    sleep .55
  done
  overview | jq -e '.opened == false' >/dev/null
  [[ $(windows | jq -c '.[0:2]') == "$pair" ]]
fi
