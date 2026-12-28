#!/usr/bin/env bash
# Prueba de integración en una sesión de Omarchy con origen flotante y destino en mosaico.
set -euo pipefail
if [[ ${SPACES_DESKTOP:-} != ready ]]; then
  exec bash "$(dirname "$0")/desktop-session.sh" --tiled 4 "$0" "$@"
fi

destination=${1:-4}
[[ $destination =~ ^[1-9][0-9]*$ ]]
[[ $(omarchy hyprland workspace layout current) == floating ]]
[[ $(omarchy hyprland workspace layout current "$destination") != floating ]]

foot --app-id="floating-move-test-$$" sleep 15 &
probe_pid=$!
trap 'kill "$probe_pid" 2>/dev/null || true' EXIT

probe_state() {
  hyprctl -j clients | jq -ce --argjson pid "$probe_pid" '
    .[] | select(.pid == $pid) | {address, workspace: .workspace.id, floating, fullscreen, at, size}'
}

sleep 1
before=$(probe_state)
jq -e '.floating and .fullscreen == 0' <<<"$before" >/dev/null
address=$(jq -r .address <<<"$before")
hyprctl dispatch "hl.dsp.window.move({workspace = \"$destination\", follow = false, window = \"address:$address\"})"
sleep 1
after=$(probe_state)
jq -e --argjson expected "$before" --argjson destination "$destination" \
  '. == ($expected | .workspace = $destination)' <<<"$after" >/dev/null || {
  printf 'El traslado al escritorio %s cambió la ventana. Antes %s, después %s\n' "$destination" "$before" "$after" >&2
  exit 1
}
