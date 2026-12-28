#!/usr/bin/env bash
# Distribuye dos ventanas, mueve el separador y rompe el grupo.
set -euo pipefail
if [[ ${SPACES_DESKTOP:-} != ready ]]; then
  exec bash "$(dirname "$0")/desktop-session.sh" --windows 3 "$0" "$@"
fi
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
form_pair() {
  shortcut z
  wait_for_layer 1
  wtype -k Right -s 60 -k Return
  sleep .25
  wait_for_layer 1
  wtype -k Return
  wait_for_layer 0
  sleep .65
  pair=$(windows | jq -c '.[0:2]')
  jq -e '.[0].at[0] > .[1].at[0] and .[0].at[1] == .[1].at[1]' <<<"$pair" >/dev/null
  address=$(jq -r '.[1].address' <<<"$pair")
}
form_pair
third=$(windows | jq -r '.[2].address // empty')
# Elevar una tercera ventana sin darle el teclado reproduce el caso que
# no se detecta mirando solo el foco. Comprobar la capa real de entrada.
wait_for_divider() {
  for attempt in {1..50}; do
    if hyprctl -j layers | jq -e --argjson visible "$1" '
      any(.. | objects; .namespace == "omarchy-spaces-divider") == $visible' >/dev/null; then return; fi
    sleep .03
  done
  echo "El separador no alcanzó la visibilidad esperada ($1)" >&2
  exit 1
}
if [[ -n $third ]]; then
  wait_for_divider true
  # Cambiar de mitad conserva la misma superficie y el arrastre en curso.
  divider_address() {
    hyprctl -j layers | jq -er '.. | objects | select(.namespace == "omarchy-spaces-divider") | .address'
  }
  divider=$(divider_address)
  focused=$(jq -r '.[0].address' <<<"$pair")
  for target in "$address" "$focused"; do
    hyprctl dispatch "hl.dsp.focus({window=\"address:$target\"})" >/dev/null
    sleep .3
    [[ $(hyprctl -j activewindow | jq -r .address) == "$target" && $(divider_address) == "$divider" ]]
  done
  # La tercera queda dentro de la mitad izquierda, lejos del tirador.
  # Darle de nuevo el primer lugar a la derecha no recupera el grupo.
  read -r x y width height < <(jq -r '.[1] | [.at[0], .at[1], (.size[0]*0.6|floor), (.size[1]*0.6|floor)] | @tsv' <<<"$pair")
  hyprctl dispatch "hl.dsp.window.resize({window=\"address:$third\",x=$width,y=$height,relative=false})" >/dev/null
  hyprctl dispatch "hl.dsp.window.move({window=\"address:$third\",x=$x,y=$y,relative=false})" >/dev/null
  hyprctl dispatch "hl.dsp.window.alter_zorder({window=\"address:$third\",mode=\"top\"})" >/dev/null
  hyprctl dispatch "hl.dsp.window.alter_zorder({window=\"address:$focused\",mode=\"top\"})" >/dev/null
  wait_for_divider false
  [[ $(hyprctl -j activewindow | jq -r .address) == "$focused" ]]
  hyprctl dispatch "hl.dsp.window.alter_zorder({window=\"address:$third\",mode=\"bottom\"})" >/dev/null
  wait_for_divider true
  read -r left top < <(hyprctl -j monitors | jq -er '.[] | select(.focused) |
    [(.x + .width / .scale / 2 - 160 | floor), (.y + .height / .scale / 2 - 100 | floor)] | @tsv')
  hyprctl dispatch "hl.dsp.window.move({window=\"address:$third\",x=$left,y=$top,relative=false})" >/dev/null
  hyprctl dispatch "hl.dsp.window.alter_zorder({window=\"address:$third\",mode=\"top\"})" >/dev/null
  wait_for_divider false
  [[ $(hyprctl -j activewindow | jq -r .address) == "$(jq -r '.[0].address' <<<"$pair")" ]]
  hyprctl dispatch "hl.dsp.window.alter_zorder({window=\"address:$third\",mode=\"bottom\"})" >/dev/null
  wait_for_divider true
fi

cover_pair() {
  local target=${third:-$address}
  hyprctl dispatch "hl.dsp.focus({window=\"address:$target\"})" >/dev/null
  hyprctl dispatch "hl.dsp.window.alter_zorder({window=\"address:$target\",mode=\"top\"})" >/dev/null
}
expect_front() {
  # El orden real de apilado puede diferir del historial de foco. La última
  # ventana del grupo conserva el teclado y ambas están por encima de la tercera.
  hyprctl -j clients | jq -e --argjson pair "$pair" --argjson workspace "$workspace" '
    [.[]|select(.workspace.id==$workspace and .mapped and (.hidden|not))][-2:]
    | map({address, at, size}) == ($pair|reverse|map({address, at, size}))' >/dev/null
  [[ $(hyprctl -j activewindow | jq -r .address) == "$(jq -r '.[0].address' <<<"$pair")" ]]
}
cursor() { hyprctl dispatch "hl.dsp.cursor.move({x=$1,y=$2})" >/dev/null; }
button() { hyprctl dispatch "hl.dsp.send_key_state({mods=\"\",key=\"mouse:272\",state=\"$1\"})" >/dev/null; }

# Reabrir la grilla mientras se recupera el grupo y comprobar que ni el
# cierre anterior ni un reintento de foco la interrumpan pasado su plazo.
cover_pair
show_grid
overview | jq -e '.groupBoxes[0] as $group | $group[2] > 1 and $group[3] > 1 and all(.placed[];
  .[0]+.[2] <= $group[0] or $group[0]+$group[2] <= .[0] or
  .[1]+.[3] <= $group[1] or $group[1]+$group[3] <= .[1])' >/dev/null
wtype -k 1
sleep .06
show_grid
sleep 1.4
overview | jq -e "$grid and .reveal == 1" >/dev/null
wtype -k Escape
sleep .6
overview | jq -e '.opened == false' >/dev/null
[[ $(hyprctl submap) == default ]]
expect_front

# Pulsar la primera miniatura mientras Esc está cerrando la grilla. El botón
# sigue apretado más tiempo que la animación para comprobar que la interrumpe.
if hyprctl -j getoption animations:enabled | jq -e .bool >/dev/null; then
  cover_pair
  show_grid
  read -r left top < <(hyprctl -j monitors | jq -er '.[] | select(.focused) | [.x, .y] | @tsv')
  read -r x y < <(overview | jq -er '.groupBoxes[0] | [.[0]+(.[2]/2|floor), .[1]+(.[3]/2|floor)] | @tsv')
  x=$((x + left))
  y=$((y + top))
  cursor "$x" "$y"
  wtype -k Escape
  overview | jq -e '.opened and .closing' >/dev/null
  for state in down up; do
    button "$state"
    # El movimiento entrega el cuadro del puntero que contiene el botón.
    x=$((x + 1))
    cursor "$x" "$y"
    sleep .55
  done
  overview | jq -e '.opened == false' >/dev/null
  expect_front
fi

# El separador cambia ambos anchos en sentidos opuestos. Un desplazamiento
# manual posterior deja de ofrecer la combinación y no restaura la geometría.
read -r x y < <(jq -r '[( (.[1].at[0]+.[1].size[0]+.[0].at[0])/2 | floor ),
  (.[0].at[1]+.[0].size[1]/2 | floor)]|@tsv' <<<"$pair")
cursor "$x" "$y"
sleep .12
button down
# send_key_state entrega el botón al cliente sin capturar el puntero
# como un ratón físico. Hacer un ajuste fino dentro de la zona sensible
# y salir de ella tras soltar para entregar el frame de Wayland.
cursor "$((x+4))" "$y"
sleep .08
button up
cursor "$((x+58))" "$y"
sleep .4
resize=$(windows)
jq -e --argjson pair "$pair" '
  . as $windows | ($pair|map(.address)) as $members |
  [$members[] as $address | $windows[] | select(.address == $address)] as $changed |
  ($changed[1].size[0] - $pair[1].size[0]) as $delta |
  $delta == 4 and $delta == ($pair[0].size[0] - $changed[0].size[0])
    and $delta == ($changed[0].at[0] - $pair[0].at[0]) and $changed[1].at == $pair[1].at' <<<"$resize" >/dev/null
show_grid
overview | jq -e '.groupBoxes|length > 0' >/dev/null
for attempt in {1..40}; do
  if overview | jq -e '.selectedGroup == 0' >/dev/null; then break; fi
  wtype -k Tab
done
overview | jq -e '.selectedGroup == 0' >/dev/null
wtype -k Return
sleep .7
[[ $(windows) == "$resize" ]]
for action in move resize; do
  if [[ $action == resize ]]; then form_pair; fi
  hyprctl dispatch "hl.dsp.window.$action({window=\"address:$address\",x=-8,y=-5,relative=true})" >/dev/null
  manual=$(windows)
  show_grid
  overview | jq -e '.groupBoxes|length == 0' >/dev/null
  wtype -k 1 -s 120
  overview | jq -e "$grid" >/dev/null
  wtype -k Escape
  sleep .6
  [[ $(windows) == "$manual" ]]
done
