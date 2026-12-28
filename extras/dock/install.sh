#!/usr/bin/env bash
# Instala el servicio que mantiene al día los lanzadores del dock.
# Con --folio-only actualiza solo el de Folio, salvo que el del dock ya esté
# activo. Compartir el servicio evita que dos procesos reescriban folio.desktop.
set -euo pipefail
# Sin resolver enlaces: la unidad debe apuntar a la carpeta estable del plugin.
directory=$(cd "$(dirname "$0")" && pwd)
units="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
data="${XDG_DATA_HOME:-$HOME/.local/share}"
unit=omarchy-dock-windows
arguments="" description="Abrir ventanas nuevas desde el dock de Omarchy"
if [[ ${1:-} == --folio-only ]] && { [[ ! -f $units/$unit.service ]] ||
    grep -q '^ExecStart=.* --folio-only$' "$units/$unit.service" ||
    ! systemctl --user is-enabled --quiet "$unit.path"; }; then
  description="Mantener actualizado el lanzador de Folio"
  arguments=" --folio-only"
fi
if [[ $data != /* || $data == *$'\n'* || $data == *$'\r'* ]]; then
  echo "XDG_DATA_HOME debe ser una ruta absoluta en una sola línea para las unidades de systemd." >&2
  exit 1
fi
mkdir -p "$units"
# El gestor de usuario puede haber arrancado con otro XDG_DATA_HOME.
# PathChanged interpreta solo los especificadores de systemd. Environment
# admite además secuencias de escape dentro de las comillas.
path_data=${data//%/%%}
environment_data=$(printf '%s' "$path_data" | sed 's/\\/\\\\/g; s/"/\\"/g')
while IFS= read -r line; do
  if [[ $line == 'PathChanged=%h/.local/share/applications' ]]; then
    printf 'PathChanged=%s/applications\n' "$path_data"
  else
    printf '%s\n' "$line"
  fi
done < "$directory/$unit.path" > "$units/$unit.path"
cat > "$units/$unit.service" <<UNIT
[Unit]
Description=$description

[Service]
Type=oneshot
Environment="XDG_DATA_HOME=$environment_data"
ExecStart=/usr/bin/python3 "${directory//%/%%}/dock_windows.py"$arguments

[Install]
WantedBy=default.target
UNIT
systemctl --user daemon-reload
systemctl --user enable "$unit.service" "$unit.path"
systemctl --user restart "$unit.service" "$unit.path"
