# La pantalla de respaldo solo se usa para anidar Hyprland. Las acciones
# siempre apuntan al socket del hijo comprobado por PID.
[[ ${SPACES_TEST_SESSION:-} == private ]] || { echo "Spaces: usá extras/test-session/run.sh para aislar la prueba." >&2; exit 1; }
parent_directory=$XDG_RUNTIME_DIR
fallback=${SPACES_PARENT_SOCKET:-}
unset SPACES_PARENT_SOCKET WAYLAND_DISPLAY WAYLAND_SOCKET DISPLAY SWAYSOCK I3SOCK HYPRLAND_INSTANCE_SIGNATURE
export XDG_RUNTIME_DIR="$parent_directory/child"
export XDG_CACHE_HOME="$XDG_RUNTIME_DIR/cache"
mkdir -p "$XDG_CACHE_HOME"

stop_process() {
  [[ -n $1 ]] || return 0
  kill "$1" 2>/dev/null || true
  wait "$1" || true
}
cleanup() {
  stop_process "${compositor:-}"
  stop_process "${parent_pid:-}"
}
trap cleanup EXIT

start_headless() {
  # GLES2 proporciona DMA-BUF al compositor hijo.
  cc -shared -fPIC -Wall -Werror tests/sway-parent.c -ldl -o "$parent_directory/parent.so" || return 1
  XDG_RUNTIME_DIR="$parent_directory" WLR_BACKENDS=headless WLR_RENDERER=gles2 WLR_LIBINPUT_NO_DEVICES=1 \
    WLR_RENDER_DRM_DEVICE="${WLR_RENDER_DRM_DEVICE:-/dev/dri/renderD128}" \
    sway --unsupported-gpu -c /dev/null >"$parent_directory/sway.log" 2>&1 &
  parent_pid=$!
  for attempt in {1..100}; do
    if [[ -S $parent_directory/wayland-1 ]]; then
      launch_child "$parent_directory/wayland-1" "$parent_directory/parent.so"
      return $?
    fi
    kill -0 "$parent_pid" 2>/dev/null || break
    sleep .05
  done
  tail -25 "$parent_directory/sway.log" >&2
  return 1
}

launch_child() {
  local instance
  LD_PRELOAD="$2" AQ_BACKEND=wayland WAYLAND_DISPLAY="$1" \
    Hyprland --config "$XDG_RUNTIME_DIR/hyprland.lua" >"$XDG_RUNTIME_DIR/compositor.log" 2>&1 &
  compositor=$!
  for attempt in {1..100}; do
    kill -0 "$compositor" 2>/dev/null || break
    instance=$(hyprctl instances -j | jq -c --argjson pid "$compositor" '.[] | select(.pid == $pid)' 2>/dev/null) || instance=""
    if [[ -n $instance ]]; then
      HYPRLAND_INSTANCE_SIGNATURE=$(jq -r .instance <<<"$instance")
      WAYLAND_DISPLAY=$(jq -r .wl_socket <<<"$instance")
      export HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY
      if [[ -S $XDG_RUNTIME_DIR/$WAYLAND_DISPLAY ]] && hyprctl -j monitors | jq -e 'length > 0' >/dev/null; then
        return 0
      fi
    fi
    sleep .05
  done
  tail -25 "$XDG_RUNTIME_DIR/compositor.log" >&2
  return 1
}

start_compositor() {
  if start_headless; then return 0; fi
  cleanup
  unset compositor parent_pid WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE
  [[ -S $fallback ]] || return 1
  echo "Spaces: no arrancó la pantalla virtual. Se abrirá Hyprland en una ventana de prueba." >&2
  launch_child "$fallback" ""
}
