#!/usr/bin/env bash
# En una sesión de Omarchy con Spaces cargado, comprobar los atajos sin enviar pulsaciones.
set -euo pipefail
if [[ ${SPACES_DESKTOP:-} != ready ]]; then
  exec bash "$(dirname "$0")/desktop-session.sh" "$0" "$@"
fi
hyprctl -j binds | jq -e '
  64 as $super | 1 as $shift |
  [.[] | select(.submap == "" and (.key | ascii_upcase) == "SPACE")] |
  if any(.modmask == ($super + $shift)) then error("Super+Shift+Espacio sigue asignado")
  elif any(.modmask == $super) then true
  else error("Falta el atajo Super+Espacio de Buscar o del menú de Omarchy")
  end
' >/dev/null
