#!/usr/bin/env bash
# Al abrir o cerrar la vista con el dedo, la ventana real no debe verse detrás
# de la que se achica. Mide píxeles en un Hyprland privado.
set -euo pipefail
if [[ ${SPACES_TEST_SESSION:-} != private ]]; then
  exec bash "$(dirname "$0")/../extras/test-session/run.sh" bash "$0" "$@"
fi
cd "$(dirname "$0")/.."
source tests/headless-parent.sh
export OMARCHY_PATH="${OMARCHY_PATH:-/usr/share/omarchy}" QT_QPA_PLATFORM=wayland
cat > "$XDG_RUNTIME_DIR/hyprland.lua" <<'LUA'
hl.monitor({ output = "", mode = "1200x800@60", position = "0x0", scale = 1 })
hl.config({ animations = { enabled = false }, input = { follow_mouse = 0 }, general = { border_size = 0 },
  decoration = { shadow = { enabled = false } } })
hl.window_rule({ match = { class = "^prueba$" }, float = true, size = {1000, 640}, move = {100, 100} })
LUA
start_compositor
[[ -z $(hyprctl configerrors) ]]

# Fondo azul liso y ventana roja: cualquier rojo fuera de la miniatura delata a la real.
mkdir -p "$HOME/.local/state/omarchy/current"
magick -size 1200x800 xc:'#0000ff' "$HOME/fondo.png"
ln -s "$HOME/fondo.png" "$HOME/.local/state/omarchy/current/background"
shell="$XDG_RUNTIME_DIR/shell"
mkdir "$shell"
ln -s "$PWD" "$shell/Plugin"
ln -s "$OMARCHY_PATH"/shell/{Commons,Ui,services,plugins} "$shell/"
cp tests/overview-backdrop.qml "$shell/shell.qml"
qs -p "$shell/shell.qml" >"$XDG_RUNTIME_DIR/qs.log" 2>&1 &
foot -a prueba -o colors-dark.background=ff0000 -o colors-dark.alpha=1 sleep 60 >/dev/null 2>&1 &

status() { qs -p "$shell/shell.qml" ipc call gmodarelli.spaces status 2>/dev/null; }
await() {
  for attempt in {1..100}; do
    if status | jq -e "$1" >/dev/null 2>&1; then return; fi
    sleep .05
  done
  echo "La vista no alcanzó el estado $1: $(status)" >&2
  tail -20 "$XDG_RUNTIME_DIR/qs.log" >&2
  exit 1
}
swipe() { hyprctl dispatch "hl.dsp.event('omarchy-spaces-overview $1 $2 $3')" >/dev/null; }
# La esquina de la ventana real queda fuera de la miniatura apenas se achica.
red_at_corner() {
  grim -t ppm -g "104,104 8x8" - | magick ppm:- -scale '1x1!' -format '%[fx:round(100*r)]' info:
}
check_hidden() {
  local red
  sleep .3
  red=$(red_at_corner)
  if ((red > 12)); then
    [[ -z ${CAPTURE:-} ]] || grim "$CAPTURE"
    echo "$1: la ventana real se ve detrás de la miniatura (rojo $red %)." >&2
    exit 1
  fi
}
await '.opened == false'
for attempt in {1..60}; do
  if hyprctl -j clients | jq -e 'any(.[]; .class == "prueba" and .size == [1000, 640])' >/dev/null; then break; fi
  sleep .05
done
sleep .4
(($(red_at_corner) == 100)) || { echo "La ventana de prueba no quedó en su lugar." >&2; exit 1; }

check_gestures() {
  local progress
  swipe up start 0
  for progress in 0.200 0.400 0.700; do
    swipe up update "$progress"
    await ".opened and (.reveal - $progress | fabs) < 0.01"
    check_hidden "$1, al abrir, recorrido $progress"
  done
  [[ -z ${CAPTURE:-} ]] || grim "$CAPTURE"
  swipe up finish 0.700
  await '.reveal == 1'
  swipe down start 0
  for progress in 0.300 0.600 0.800; do
    swipe down update "$progress"
    await ".opened and (.reveal - (1 - $progress) | fabs) < 0.01"
    check_hidden "$1, al cerrar, recorrido $progress"
  done
  swipe down finish 0.800
  await '.opened == false'
  sleep .2
  (($(red_at_corner) == 100)) || { echo "$1: la ventana real no volvió a verse al cerrar." >&2; exit 1; }
}
check_gestures "Imagen de fondo"

# Restaurar un grupo también acerca las miniaturas a sus ventanas reales.
address=$(hyprctl -j clients | jq -r '.[] | select(.class == "prueba") | .address')
swipe up start 0
swipe up finish 1
await '.reveal == 1'
qs -p "$shell/shell.qml" ipc call test restoreGroup "${address#0x}" 0.5
check_hidden "Al restaurar un grupo"
qs -p "$shell/shell.qml" ipc call test restoreGroup "${address#0x}" 1
swipe down start 0
swipe down finish 1
await '.opened == false'

# Deslizar a otro escritorio mueve una captura: en el lugar que deja la
# ventana tiene que verse el escritorio vecino, no la ventana real.
slide() { hyprctl dispatch "hl.dsp.event('omarchy-spaces-slide $*')" >/dev/null; }
slide start 1 1 0 2
for progress in 0.3 0.6; do
  slide update 1 "$progress"
  sleep .6
  red=$(grim -t ppm -g "1080,400 8x8" - | magick ppm:- -scale '1x1!' -format '%[fx:round(100*r)]' info:)
  ((red <= 12)) || { echo "Deslizamiento lateral $progress: se ve la ventana real (rojo $red %)." >&2; exit 1; }
done
slide cancel 1
sleep .3
(($(red_at_corner) == 100)) || { echo "La ventana no volvió tras cancelar el deslizamiento." >&2; exit 1; }

# Un video de fondo no se puede dibujar en la vista, pero también debe tapar.
ln -sfn "$HOME/fondo.mp4" "$HOME/.local/state/omarchy/current/background"
swipe up start 0
swipe up finish 1
await '.reveal == 1 and .background == ""'
swipe down start 0
swipe down finish 1
await '.opened == false'
sleep .2
check_gestures "Video de fondo"
echo "Fondo de la vista de tareas verificado"
