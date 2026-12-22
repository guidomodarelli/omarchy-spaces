#!/usr/bin/env bash
# Ejecutar en una sesión de prueba de Hyprland con foot, dos o más ventanas en
# el escritorio activo y otro escritorio en el mismo monitor.
# Las tarjetas deben quedarse quietas al reordenar el escritorio que se ve, y
# una ventana nueva debe aparecer en su lugar, sin volar desde la esquina.
set -euo pipefail

overview() { omarchy-shell gmodarelli.spaces status; }
samples=$(mktemp)
cleanup() {
  [[ -z ${opened_window:-} ]] || kill "$opened_window" 2>/dev/null || true
  overview | jq -e '.opened' >/dev/null && omarchy-shell gmodarelli.spaces missionControl || true
  rm -f -- "$samples"
}
fail() { echo "$1" >&2; exit 1; }

# Estados sucesivos durante el doble de lo que dura la animación (320 ms).
sample() {
  local deadline=$((${EPOCHREALTIME/[.,]/} + 700000))
  : > "$samples"
  while ((${EPOCHREALTIME/[.,]/} < deadline)); do overview >> "$samples"; echo >> "$samples"; done
  (($(jq -s length "$samples") >= 8)) || fail "Muy pocas muestras para ver la animación"
}

overview | jq -e '.opened == false and .windows >= 2' >/dev/null || fail "Hacen falta dos ventanas y la vista cerrada"
trap cleanup EXIT
omarchy-shell gmodarelli.spaces missionControl
sleep 1
before=$(overview)
jq -e '.opened and .reveal == 1' <<<"$before" >/dev/null || fail "La vista no abrió"
origin=$(jq -r '.workspace' <<<"$before")
other=$(jq -r --argjson origin "$origin" '[.spaces[] | select((.isNew | not) and .id != $origin)][0].id // empty' <<<"$before")
[[ -n $other ]] || fail "Hace falta otro escritorio en el monitor"

for move in "$origin, $other" "$other, $origin"; do
  hyprctl eval "omarchy_spaces_desktop_move($move)" >/dev/null
  sample
  jq -se --argjson before "$before" 'all(.placed == $before.placed)' "$samples" >/dev/null \
    || fail "Las tarjetas se movieron al reordenar ($move): $(jq -c '.placed' "$samples" | uniq | head -3)"
done

foot sleep 30 &
opened_window=$!
sample
# Comparar cada tarjeta nueva con su tamaño final: nunca nace encogida.
jq -se --argjson count "$(jq '.placed | length' <<<"$before")" '
  last.placed as $final | ($final | length) == $count + 1
  and all(.[] | select((.placed | length) == $count + 1); .placed[-1][2] >= $final[-1][2] / 2)' "$samples" >/dev/null \
  || fail "La ventana nueva voló desde la esquina: $(jq -c '.placed[-1]' "$samples" | uniq | head -4)"
echo "Reordenar y abrir ventanas conserva las tarjetas en su lugar"
