#!/bin/bash
# Abre los links en el escritorio (workspace) de Hyprland donde estás.
#
# Omarchy manda cada link al navegador que ya está corriendo y después enfoca su
# ventana: si esa ventana vive en otro escritorio, Hyprland te lleva hasta ahí.
# Este lanzador ocupa el lugar de omarchy-launch-browser en el desktop entry
# omarchy-browser.desktop (lo instala install.sh):
#   - si el escritorio actual ya tiene una ventana del navegador, la enfoca y le
#     deja el link a omarchy-launch-browser, que abre la pestaña en ella;
#   - si no tiene, abre una ventana nueva del navegador en este escritorio.
# Sin URL (el lanzador de apps), con --private o fuera de Hyprland, delega todo
# en omarchy-launch-browser.

set -u

readonly LOG_TAG="open-link-here"

# Sale delegando en el lanzador de Omarchy, que conserva su comportamiento.
delegate_to_omarchy() {
  exec omarchy-launch-browser "$@"
}

log_warning() {
  echo "$LOG_TAG: $*" >&2
  command -v systemd-cat >/dev/null 2>&1 && printf '%s\n' "$*" | systemd-cat -t "$LOG_TAG" -p warning
}

# Imprime "<Exec>\t<StartupWMClass>" del desktop entry del navegador por defecto,
# leyendo los mismos data dirs, en el mismo orden, que omarchy-launch-browser.
read_browser_entry() {
  local desktop_entry_id=$1 data_dir entry line browser_exec="" browser_class=""
  local -a data_dirs
  IFS=: read -ra data_dirs <<<"${XDG_DATA_HOME:-$HOME/.local/share}:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
  for data_dir in "${data_dirs[@]}"; do
    entry="$data_dir/applications/$desktop_entry_id"
    [[ -f $entry ]] || continue
    while IFS= read -r line || [[ -n $line ]]; do
      line=${line%$'\r'}
      if [[ -z $browser_exec && $line == Exec=* ]]; then
        browser_exec=${line#Exec=}
        browser_exec=${browser_exec%% *}
      elif [[ -z $browser_class && $line == StartupWMClass=* ]]; then
        browser_class=${line#StartupWMClass=}
      fi
      [[ -n $browser_exec && -n $browser_class ]] && break
    done <"$entry"
    break
  done
  [[ -n $browser_exec ]] || return 1
  printf '%s\t%s\n' "$browser_exec" "$browser_class"
}

# Dirección de la ventana del navegador enfocada más recientemente en el
# workspace dado, o nada. Las web apps de Omarchy (chrome --app) tienen otra
# clase y no cuentan.
find_browser_window_on_workspace() {
  local workspace_id=$1 class_pattern=$2
  hyprctl clients -j 2>/dev/null | jq -r --argjson workspace "$workspace_id" --arg pattern "$class_pattern" '
    [.[] | select(.workspace.id == $workspace and ((.class // "") | test($pattern; "i")))]
    | sort_by(.focusHistoryID) | first.address // empty'
}

focus_window() {
  local address=$1
  hyprctl dispatch "hl.dsp.focus({ window = \"address:$address\" })" >/dev/null 2>&1 ||
    hyprctl dispatch focuswindow "address:$address" >/dev/null 2>&1
}

# Abre una ventana nueva sin pasar por omarchy-launch-browser: ese enfoca la
# última ventana del navegador apenas le entrega el link, antes de que aparezca
# la nueva, y eso te llevaría al otro escritorio.
open_new_window() {
  local browser_exec=$1
  shift
  if omarchy-cmd-browser-handoff "$browser_exec" --new-window "$@"; then
    return 0
  fi
  systemd-run --user --quiet --collect --unit="open-link-here-$(date +%s%N)" \
    --property=StandardOutput=null --property=StandardError=null \
    uwsm-app -- "$browser_exec" --new-window "$@"
}

main() {
  (($# > 0)) || delegate_to_omarchy "$@"
  [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] || delegate_to_omarchy "$@"
  local argument
  for argument in "$@"; do
    [[ $argument == --private ]] && delegate_to_omarchy "$@"
  done

  local desktop_entry_id browser_entry browser_exec browser_class class_pattern workspace_id window_address
  if ! desktop_entry_id=$(omarchy-cmd-default-browser) || ! browser_entry=$(read_browser_entry "$desktop_entry_id"); then
    log_warning "no se encontró el navegador por defecto (omarchy-cmd-default-browser); se delega en omarchy-launch-browser."
    delegate_to_omarchy "$@"
  fi
  IFS=$'\t' read -r browser_exec browser_class <<<"$browser_entry"
  if [[ -n $browser_class ]]; then
    class_pattern="^${browser_class}$"
  else
    class_pattern="^$(basename "$browser_exec" -stable).*$"
  fi

  if ! workspace_id=$(hyprctl activeworkspace -j 2>/dev/null | jq -er '.id'); then
    log_warning "hyprctl activeworkspace no devolvió el workspace activo; se delega en omarchy-launch-browser."
    delegate_to_omarchy "$@"
  fi

  window_address=$(find_browser_window_on_workspace "$workspace_id" "$class_pattern")
  if [[ -n $window_address ]]; then
    # El navegador le da la pestaña a su última ventana enfocada, y
    # omarchy-launch-browser enfoca esa misma: las dos pasan a ser esta.
    focus_window "$window_address"
    delegate_to_omarchy "$@"
  fi

  open_new_window "$browser_exec" "$@"
}

main "$@"
