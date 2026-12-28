#!/usr/bin/env bash
# Deja Spaces funcionando en este equipo: compila sus componentes, pone su
# widget en la barra, lo carga en Hyprland y activa el diseño del escritorio.
# Con --defer-layout no activa el diseño, para hacerlo después de colocar otro
# widget (setup_desktop.py). Se puede repetir.
set -euo pipefail
extras=$(cd "$(dirname "$0")/.." && pwd)
plugin=gmodarelli.spaces
# Widget de Omarchy que muestra 10 escritorios por monitor y separa los demás.
replaced=omarchy.workspaces
scan_attempts=20
scan_delay=${SPACES_SCAN_DELAY:-0.25}

fail() {
  echo "Spaces: $*" >&2
  exit 1
}

build_components() {
  local component
  mkdir -p "${XDG_STATE_HOME:-$HOME/.local/state}/omarchy-spaces"
  for component in titlebars snap scroll quake; do
    bash "$extras/$component/build.sh" || fail "no se pudo compilar $component. Revisá la salida de $extras/$component/build.sh."
  done
}

# El shell registra los plugins de forma asíncrona.
registered_plugins() {
  local plugins attempt
  for ((attempt = 0; attempt <= scan_attempts; attempt++)); do
    plugins=$(omarchy plugin list --json 2>/dev/null) || plugins='[]'
    if jq -e --arg id "$plugin" 'any(.[]; .id == $id and ((.kinds // []) | index("bar-widget")))' >/dev/null 2>&1 <<<"$plugins"; then
      printf '%s' "$plugins"
      return
    fi
    ((attempt > 0)) || omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
    ((attempt == scan_attempts)) || sleep "$scan_delay"
  done
  return 1
}

# Habilitar con la ubicación en una sola operación también mueve un widget
# existente. Con bar put, el primer enable ya había fijado su lugar.
place_widget() {
  local plugins
  plugins=$(registered_plugins) || fail "el shell de Omarchy todavía no ve su widget. Ejecutá omarchy restart shell y repetí la instalación."
  if jq -e --arg id "$replaced" 'any(.[]; .id == $id and .enabled)' >/dev/null <<<"$plugins"; then
    omarchy plugin enable "$plugin" --after "$replaced" && omarchy plugin disable "$replaced" ||
      fail "no se pudo reemplazar $replaced por $plugin en la barra."
  else
    omarchy plugin enable "$plugin" || fail "no se pudo poner $plugin en la barra."
  fi
}

load_in_hyprland() {
  local config="${XDG_CONFIG_HOME:-$HOME/.config}"
  local bindings="$config/hypr/bindings.lua" loader="omarchy/plugins/$plugin/hypr/spaces.lua"
  # En la carpeta habitual la línea no lleva el usuario y sirve en otro equipo.
  if [[ $config == "$HOME/.config" ]]; then
    loader="dofile(os.getenv(\"HOME\") .. \"/.config/$loader\")"
  else
    loader="dofile(\"$config/$loader\")"
  fi
  grep -Fxqs -- "$loader" "$bindings" && return
  mkdir -p "${bindings%/*}"
  printf '\n%s\n' "$loader" >> "$bindings" || fail "no se pudo agregar la carga del plugin a $bindings."
}

[[ ${1:-} == "" || $1 == --defer-layout ]] || fail "opción desconocida: $1. Solo existe --defer-layout."
build_components
place_widget
load_in_hyprland
[[ ${1:-} == --defer-layout ]] || python3 -B "$extras/desktop/setup_desktop.py"
