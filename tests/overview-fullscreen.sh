#!/usr/bin/env bash
# Al empezar el gesto, una ventana en pantalla completa no debe parpadear:
# hasta que la vista la tapa, no puede dibujarse nada encima de ella.
set -euo pipefail
if [[ ${SPACES_DESKTOP:-} != ready ]]; then
  exec bash "$(dirname "$0")/desktop-session.sh" --windows 1 "$0" "$@"
fi
frames="$XDG_RUNTIME_DIR/frames"
mkdir "$frames"
swipe() { hyprctl dispatch "hl.dsp.event(\"omarchy-spaces-overview $1 $2 $3\")" >/dev/null; }
wait_for_state() {
  for attempt in {1..60}; do
    if omarchy-shell gmodarelli.spaces status | jq -e "$1" >/dev/null; then return 0; fi
    sleep .05
  done
  echo "La vista no alcanzó el estado $1." >&2
  return 1
}
hyprctl dispatch 'hl.dsp.cursor.move({ x = 800, y = 900 })' >/dev/null
hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = "fullscreen" })' >/dev/null
for attempt in {1..60}; do
  if hyprctl -j clients | jq -e 'any(.[]; .fullscreen == 2 and .size == [1600, 960])' >/dev/null; then break; fi
  sleep .05
done
sleep .8

# Media pantalla, sin el cursor de la terminal ni el aviso de Hyprland.
capture() {
  local number=0
  while [[ ! -e $frames/stop ]]; do
    grim -t ppm -g "0,30 900x600" "$frames/$1-$(printf %03d "$number").ppm"
    number=$((number + 1))
  done
}
for round in {1..6}; do
  capture "$round" &
  recorder=$!
  sleep .08
  swipe up start 0
  swipe up update 0.5
  sleep .3
  touch "$frames/stop"
  wait "$recorder"
  rm "$frames/stop"
  swipe up finish 0
  wait_for_state '.opened == false'
done

untouched=0
for frame in "$frames"/*.ppm; do
  # Con la ventana todavía en su lugar, el borde conserva su color exacto o
  # apenas teñido. Tapada, lo reemplaza el fondo del escritorio.
  read -r red deviation < <(magick "$frame" -format '%[fx:round(255*p{2,300}.r)] %[fx:round(25500*standard_deviation)]\n' info:)
  center=$(magick "$frame" -format '%[fx:round(255*p{800,300}.r)]' info:)
  ((center == 96)) || { echo "$(basename "$frame"): la ventana cambió de color al abrir la vista (rojo $center, esperado 96)." >&2; exit 1; }
  ((red > 60)) || continue
  untouched=$((untouched + 1))
  ((red == 96 && deviation <= 2)) || { echo "$(basename "$frame"): se dibujó algo sobre la ventana antes de taparla (rojo $red, variación $deviation)." >&2; exit 1; }
done
((untouched >= 6)) || { echo "No se capturó el comienzo del gesto." >&2; exit 1; }
echo "La ventana en pantalla completa no parpadea ($untouched cuadros antes de taparla)"
