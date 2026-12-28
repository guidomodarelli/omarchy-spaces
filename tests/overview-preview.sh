#!/usr/bin/env bash
# Orden, confirmación, cancelación e interrupciones de la vista previa.
set -euo pipefail
if [[ ${SPACES_DESKTOP:-} != ready ]]; then
  exec bash "$(dirname "$0")/desktop-session.sh" --windows 3 "$0" "$@"
fi

overview() { omarchy-shell gmodarelli.spaces status; }
workspace=$(overview | jq -er 'select(.opened == false and .windows >= 3) | .workspace')
hyprctl -j getoption input:resolve_binds_by_sym | jq -e '.bool' >/dev/null
windows() {
  hyprctl -j clients | jq -c --argjson workspace "$workspace" '
    [.[] | select(.workspace.id == $workspace and .mapped and (.hidden | not))
      | {address, at, size, floating, focusHistoryID}]'
}
stack() { jq -c 'map(.address)'; }
history() { jq -c 'sort_by(.focusHistoryID) | map(.address)'; }
active() { hyprctl -j activewindow | jq -r '.address'; }

wait_for_state() {
  local state
  for attempt in {1..60}; do
    state=$(overview)
    if jq -e "$1" <<<"$state" >/dev/null; then
      printf '%s\n' "$state"
      return
    fi
    sleep .025
  done
  echo "Alt + grave esperaba $1 y obtuvo $(jq -c '{opened, closing, mode, previews, selected}' <<<"$state")" >&2
  return 1
}

before=$(windows)
jq -e 'length >= 3 and all(.floating)' <<<"$before" >/dev/null
origin=$(active)
preview='.opened and .mode == "single" and .previews == 1 and (.placed | length) == 1
  and .reveal == 1 and .previewScale == 0.92 and (.previewZooming | not)
  and .previewOpacity == 1 and .previewDesktopReady and (.backdropReady | not)'
closed='.opened == false and .previews == 0 and .previewOpacity == 0 and (.previewZooming | not)'
animations=$(hyprctl -j getoption animations:enabled | jq '.bool')
overview | jq -e --argjson animations "$animations" '((.previewFadeDuration > 0) == $animations) and ((.previewReturnDuration > 0) == $animations)' >/dev/null
# La ventana activa y su halo comparten el mismo color de acento.
gradient_rgb() {
  hyprctl -j getoption "$1" | jq -er '.gradient | split(" ")[0] | .[-6:]'
}
hyprctl -j getoption decoration:shadow:enabled | jq -e '.bool' >/dev/null
[[ $(gradient_rgb general:col.active_border) == "$(gradient_rgb decoration:shadow:color)" ]]
[[ $(gradient_rgb general:col.active_border) != "$(gradient_rgb general:col.inactive_border)" ]]

# Esperar a que la segunda captura esté lista. Ninguna de las dos ventanas
# puede subir al frente ni modificar el historial mientras se recorre.
wtype -M alt -P Alt_L -s 40 -k grave -s 660 -k grave -s 720 -k Escape -s 500 -p Alt_L -m alt &
typing=$!
first=$(wait_for_state "$preview" | jq -er '.selectedAddress')
[[ "0x$first" != "$origin" && $(windows) == "$before" ]]
second=$(wait_for_state "$preview and .selectedAddress != \"$first\"")
[[ $(windows) == "$before" && $(active) == "$origin" ]]
jq -e --argjson before "$before" '
  . as $status | $before[] | select(.address == "0x" + $status.selectedAddress)
  | .size == [$status.placed[0].width, $status.placed[0].height]' <<<"$second" >/dev/null
wait_for_state "$closed" >/dev/null
# Comprobar la cancelación con Alt aún apretado y después de soltarlo.
kill -0 "$typing"
[[ $(hyprctl submap) == default && $(windows) == "$before" ]]
wait "$typing"
sleep .6
[[ $(windows) == "$before" && $(active) == "$origin" ]]

# Shift invierte la marcha desde la primera pulsación. Volver al origen y
# continuar hacia adelante conserva la escala y el orden hasta confirmar.
wtype -M alt -P Alt_L -s 40 -M shift -k grave -s 660 -m shift -k grave -s 480 -k grave -s 520 \
  -M shift -k Escape -s 220 -m shift -p Alt_L -m alt &
typing=$!
previous=$(wait_for_state "$preview" | jq -er '.selectedAddress')
[[ "$previous" != "$first" && "0x$previous" != "$origin" ]]
wait_for_state "$preview and .selectedAddress == \"${origin#0x}\"" >/dev/null
wait_for_state "$preview and .selectedAddress == \"$first\"" >/dev/null
[[ $(windows) == "$before" ]]
wait "$typing"
wait_for_state "$closed" >/dev/null
[[ $(windows) == "$before" && $(active) == "$origin" ]]

# Cancelar durante la entrada y reabrir antes del fin del primer zoom.
# La selección nueva debe seguir visible después del plazo del gesto anterior.
wtype -M alt -P Alt_L -s 40 -k grave -s 80 -k Escape -s 60 -k grave -s 900 -k Escape -p Alt_L -m alt &
typing=$!
wait_for_state "$preview and .selectedAddress == \"$first\"" >/dev/null
sleep .25
overview | jq -e "$preview" >/dev/null
wait "$typing"
wait_for_state "$closed" >/dev/null
[[ $(windows) == "$before" && $(active) == "$origin" ]]

# La suelta elige exactamente la ventana vista, sin reordenar el resto.
wtype -M alt -P Alt_L -s 40 -k grave -s 130 -k grave -s 700 -p Alt_L -m alt &
typing=$!
chosen=$(wait_for_state "$preview and .selectedAddress != \"$first\"" | jq -er '"0x" + .selectedAddress')
[[ $(windows) == "$before" && "$chosen" != "$origin" ]]
if [[ $animations == true ]]; then
  # El foco ya cambió durante la vuelta. El escritorio sigue ampliándose
  # desde la escala visible y la capa ya no retiene el teclado.
  wait_for_state '.closing and .previewReturning and .previewScale > 0.92 and .previewScale < 1' >/dev/null
  [[ $(active) == "$chosen" && $(hyprctl submap) == default ]]
fi
wait "$typing"
wait_for_state "$closed" >/dev/null
sleep .6
after=$(windows)
[[ $(active) == "$chosen" && $(hyprctl submap) == default ]]
for order in stack history; do
  original=$("$order" <<<"$before" | jq -c --arg chosen "$chosen" 'map(select(. != $chosen))')
  remaining=$("$order" <<<"$after" | jq -c --arg chosen "$chosen" 'map(select(. != $chosen))')
  [[ "$original" == "$remaining" ]]
done
[[ $(stack <<<"$after" | jq -r 'last') == "$chosen" ]]

# Alt + Tab debe poder interrumpir la vista previa sin que una respuesta
# tardía vuelva a seleccionar la ventana que se estaba mirando.
wtype -M alt -P Alt_L -s 40 -k grave -s 200 -k Tab -s 100 -p Alt_L -m alt
wait_for_state "$closed" >/dev/null
sleep .6
[[ $(active) == "$origin" && $(hyprctl submap) == default ]]

# Confirmar durante el fundido también debe elegir el último toque.
wtype -M alt -P Alt_L -s 40 -k grave -s 80 -k grave -s 55 -p Alt_L -m alt
wait_for_state "$closed" >/dev/null
sleep .6
[[ $(active) == "$chosen" && $(hyprctl submap) == default ]]

# Un nuevo atajo puede invertir el zoom de salida. Cancelar esa segunda
# vista mantiene la decisión ya confirmada por el primer gesto.
wtype -M alt -P Alt_L -s 40 -k grave -s 560 -p Alt_L -m alt -s 55 \
  -M alt -P Alt_L -k grave -s 800 -k Escape -p Alt_L -m alt &
typing=$!
confirmed=$(wait_for_state "$preview" | jq -er '"0x" + .selectedAddress')
wait_for_state "$preview and .selectedAddress != \"${confirmed#0x}\"" >/dev/null
[[ $(active) == "$confirmed" ]]
wait "$typing"
wait_for_state "$closed" >/dev/null
sleep .6
[[ $(active) == "$confirmed" && $(hyprctl submap) == default ]]
