#!/usr/bin/env bash
# FileView real, sin conexión al escritorio ni a los datos personales.
set -euo pipefail
if [[ ${SPACES_TEST_SESSION:-} != private ]]; then
  exec bash "$(dirname "$0")/../extras/test-session/run.sh" bash "$0" "$@"
fi
cd "$(dirname "$0")/.."
temporary=$(mktemp -d)
config="$temporary/shell.qml"
export HOME="$temporary/home" XDG_STATE_HOME="$temporary/state" XDG_RUNTIME_DIR="$temporary"
export QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=generic QT_QUICK_BACKEND=software
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE
file="$XDG_STATE_HOME/omarchy-spaces/snap-layouts.json"

cleanup() {
  if [[ -n "${process:-}" ]]; then
    kill "$process" 2>/dev/null || true
    wait "$process" || true
  fi
  rm -rf -- "$temporary"
}
trap cleanup EXIT
# Quickshell requiere que las importaciones estén en la raíz de la configuración.
mkdir "$temporary/Store"
cp tests/snap-storage.qml "$config"
ln -s "$PWD/SnapLayouts.qml" "$PWD/lib" "$temporary/Store/"
qs -p "$config" >"$temporary/log" 2>&1 &
process=$!
storage() { timeout 3 qs -p "$config" ipc call storage "$@"; }
expect() {
  local state
  for attempt in {1..80}; do
    if state=$(storage status 2>/dev/null) && jq -e "(.writing == false) and ($1)" <<<"$state" >/dev/null 2>&1; then return; fi
    kill -0 "$process" 2>/dev/null || break
    sleep .035
  done
  tail -10 "$temporary/log" >&2
  echo "Almacenamiento de diseños. Se esperaba $1 y se obtuvo $state" >&2
  exit 1
}

expect '.ready and .saved == []'
# Obligar a fallar incluso si la prueba se ejecuta como root. El segundo
# intento envía exactamente el mismo diseño después de liberar el destino.
mkdir -p "$file"
storage save
expect '.issue == "snap.writeError" and .saved == []'
rmdir "$file"
storage save
expect '.issue == "" and .saved[0].name == "Trabajo"'
jq -e '.version == 1 and (.layouts | length) == 1' "$file" >/dev/null
storage save
expect '.issue == "" and (.saved | length) == 1'
mv "$file" "$temporary/valid"
printf '{' > "$file"
storage retry
expect '.ready == false and .issue == "snap.readError"'
storage save
[[ $(cat "$file") == '{' ]]
mv "$temporary/valid" "$file"
storage retry
expect '.ready and .issue == "" and .saved[0].name == "Trabajo"'
