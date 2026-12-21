#!/usr/bin/env bash
# En Hyprland de prueba. Dos superficies opacas de distinto color permiten
# detectar si una miniatura tapa a la activa aunque nunca haya tomado el foco.
set -euo pipefail
overview() { omarchy-shell gmodarelli.spaces status; }
workspace=$(overview | jq -er 'select(.opened == false and .workspace > 0) | .workspace')
hyprctl -j getoption input:resolve_binds_by_sym | jq -e .bool >/dev/null
name="spaces-cancel-$$"
pids=()
cleanup() {
  for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done
  wait || true
}
trap cleanup EXIT
read -r x y < <(hyprctl -j monitors | jq -er '.[] | select(.focused) |
  [.x + (.width / .scale / 2 | floor), .y + (.height / .scale / 2 | floor)] | @tsv')
launch() {
  local class="$name-$1" address
  foot --app-id="$class" -o "colors-dark.background=$2" -o "colors-dark.alpha=1" sleep 20 &
  pids+=("$!")
  for attempt in {1..100}; do
    address=$(hyprctl -j clients | jq -r --arg class "$class" --argjson workspace "$workspace" '
      .[] | select(.class==$class and .mapped and .workspace.id==$workspace) | .address')
    [[ -z $address ]] || break
    sleep .03
  done
  [[ "$address" =~ ^0x[0-9a-f]+$ ]]
  hyprctl dispatch "hl.dsp.window.float({window=\"address:$address\",action=\"on\"})" >/dev/null
  hyprctl dispatch "hl.dsp.window.resize({window=\"address:$address\",x=680,y=420,relative=false})" >/dev/null
  hyprctl dispatch "hl.dsp.window.move({window=\"address:$address\",x=$((x-340)),y=$((y-210)),relative=false})" >/dev/null
  hyprctl dispatch "hl.dsp.focus({window=\"address:$address\"})" >/dev/null
  launched="$address"
}
launch fondo e04030
behind=$launched
launch frente 2050e0
front=$launched
sleep .55
[[ $(hyprctl -j activewindow | jq -r .address) == "$front" ]]
blue_at_center() {
  grim -t ppm -g "$x,$y 4x4" - | magick ppm:- -scale '1x1!' -format '%[fx:b>r]' info:
}
[[ $(blue_at_center) == 1 ]]
wtype -M logo -P Super_L -s 40 -k Tab -s 40 -p Super_L -m logo
sleep .6
count=$(overview | jq -er 'select(.opened and .reveal==1) | .windows + (.groupBoxes | length)')
for ((index = 0; index < count; index++)); do
  if [[ $(overview | jq -r .selectedAddress) == "${behind#0x}" ]]; then break; fi
  wtype -k Right
done
[[ $(overview | jq -r .selectedAddress) == "${behind#0x}" ]]
wtype -k Escape
sleep .15
if [[ $(blue_at_center) != 1 ]]; then
  echo "Al cancelar Super + Tab, la miniatura marcada cubrió la ventana original del escritorio $workspace." >&2
  exit 1
fi
sleep .65
overview | jq -e '.opened == false' >/dev/null
[[ $(hyprctl -j activewindow | jq -r .address) == "$front" && $(blue_at_center) == 1 ]]
