#!/usr/bin/env bash
# Apunta la copia del usuario de omarchy-browser.desktop (el manejador de
# http/https, que Omarchy pide no cambiar) a open-link-here.sh.
set -euo pipefail
# Sin resolver enlaces: el lanzador debe apuntar a la carpeta estable del plugin.
launcher="$(cd "$(dirname "$0")" && pwd)/open-link-here.sh"
name=omarchy-browser.desktop
applications="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
entry="$applications/$name"
source_entry="${OMARCHY_PATH:-/usr/share/omarchy}/applications/$name"
# Sin comillas: xdg-mime toma la primera palabra del Exec tal cual y descarta
# el manejador si no la encuentra.
if [[ $launcher == *[!a-zA-Z0-9_./+-]* ]]; then
  echo "La ruta $launcher tiene espacios o caracteres que xdg-open no admite en un lanzador. Mové el plugin a una ruta sin ellos." >&2
  exit 1
fi
exec_line="Exec=$launcher %U"
[[ -f $entry ]] && grep -Fxq -- "$exec_line" "$entry" && exit 0
base=$entry
[[ -f $base ]] || base=$source_entry
if [[ ! -f $base ]]; then
  echo "No está $source_entry: hace falta el lanzador del navegador de Omarchy." >&2
  exit 1
fi
mkdir -p "$applications"
content=$(awk -v exec_line="$exec_line" '/^Exec=/ { print exec_line; next } { print }' "$base")
printf '%s\n' "$content" > "$entry"
if command -v update-desktop-database >/dev/null; then
  update-desktop-database "$applications" >/dev/null 2>&1 || true
fi
