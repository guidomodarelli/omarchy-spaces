#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source extras/test-session/crash-watch.bash
unit=spaces-test-04643645-fe0a-46d9-aff4-ff974de9b50f.scope
crash=fc2e22bc6ee647b6b90729ab34a250b1
# Misma aplicación en una prueba y en la sesión normal, más un OOM y datos incompletos.
events=$(jq -cn --arg unit "$unit" --arg crash "$crash" '
  {MESSAGE_ID:$crash,COREDUMP_USER_UNIT:$unit,COREDUMP_EXE:"/usr/lib/xdg-desktop-portal-hyprland"} |
  (. + {id:1}), (. + {id:2,COREDUMP_USER_UNIT:"xdg-desktop-portal-hyprland.service"}),
  (. + {id:3,MESSAGE_ID:"d989611b15e44c9dbf31e3c81256e4ed"}),
  (del(.COREDUMP_USER_UNIT) + {id:4}), (. + {id:5,COREDUMP_USER_UNIT:[1,2]}),
  (. + {id:6,COREDUMP_USER_UNIT:"app-Hyprland-foot-37cec7ac.scope",COREDUMP_CWD:"/tmp"})')
filter_crashes <<<"$events" | jq -es 'map(.id)==[2,3,4,5,6]' >/dev/null

# Comprobar el límite real de la sesión y el código de salida del comando.
result=0
bash extras/test-session/run.sh bash -ec '
  [[ -z ${DISPLAY:-}${WAYLAND_DISPLAY:-}${HYPRLAND_INSTANCE_SIGNATURE:-} ]]
  [[ $XDG_RUNTIME_DIR == "${XDG_RUNTIME_DIR}" ]]
  [[ -d $HOME && $HOME == "$XDG_RUNTIME_DIR/home" ]]
  [[ $DBUS_SESSION_BUS_ADDRESS != "$1" ]]
  names=$(dbus-send --session --print-reply=literal --dest=org.freedesktop.DBus /org/freedesktop/DBus \
    org.freedesktop.DBus.ListActivatableNames)
  [[ $(tr -d "[:space:]" <<<"$names") == "array[org.freedesktop.DBus]" ]]
  exit 42
' prueba "${DBUS_SESSION_BUS_ADDRESS:-}" || result=$?
[[ $result == 42 ]]

if [[ -S ${XDG_RUNTIME_DIR:-}/systemd/private ]]; then
  # Un exec descarta las trampas de salida de la shell de prueba.
  child=$(bash extras/test-session/run.sh bash -c 'sleep 20 >/dev/null & echo "$!"; exec true')
  # Un supervisor puede demorar la recolección de un hijo ya terminado.
  [[ $child =~ ^[1-9][0-9]*$ ]]
  if [[ -d /proc/$child ]]; then
    grep -q '^State:[[:space:]]*Z' "/proc/$child/status" || [[ ! -d /proc/$child ]]
  fi
fi
