#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
set -eu
parent="$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY"
XDG_RUNTIME_DIR=$(mktemp -d) || exit 1
export XDG_RUNTIME_DIR
unset HYPRLAND_INSTANCE_SIGNATURE
cat > "$XDG_RUNTIME_DIR/hyprland.lua" <<LUA
hl.monitor({output="",mode="1280x800@60",position="0x0",scale=1})
hl.config({animations={enabled=false}})
hl.window_rule({name="float",match={class=".*"},float=true,size={600,400},center=true})
dofile("/usr/share/omarchy/default/hypr/bootstrap.lua")
dofile("$PWD/hypr/titlebars.lua")
require("default.hypr.workspace-modes").apply()
LUA
trap 'rm -rf "$XDG_RUNTIME_DIR"' EXIT
export XDG_CACHE_HOME="$XDG_RUNTIME_DIR/cache"
CXXFLAGS="${CXXFLAGS:-} -Werror=narrowing" bash extras/titlebars/build.sh
[[ -s "$XDG_CACHE_HOME/omarchy-spaces/titlebars/titlebars.so" ]]
AQ_BACKEND=wayland WAYLAND_DISPLAY="$parent" HYPRLAND_NO_SD_NOTIFY=1 HYPRLAND_NO_SD_VARS=1 Hyprland --config "$XDG_RUNTIME_DIR/hyprland.lua" >"$XDG_RUNTIME_DIR/compositor.log" 2>&1 &
compositor=$!
trap 'kill "$compositor" || true; wait "$compositor" || true; rm -rf "$XDG_RUNTIME_DIR"' EXIT
sleep 1
export HYPRLAND_INSTANCE_SIGNATURE=$(hyprctl instances -j|jq -r '.[0].instance')
export WAYLAND_DISPLAY=$(hyprctl instances -j|jq -r '.[0].wl_socket')
[[ -n $HYPRLAND_INSTANCE_SIGNATURE && $HYPRLAND_INSTANCE_SIGNATURE != null ]] || exit 1
hyprctl reload
sleep .4
[[ -z $(hyprctl configerrors) ]]
hyprctl getoption plugin:hyprbars:bar_title_enabled -j | jq -e '.bool == true'
hyprctl getoption plugin:hyprbars:bar_text_align -j | jq -e '.str == "left"'
hyprctl getoption plugin:hyprbars:bar_app_icon -j | jq -e '.bool == true'
foot -T "Notas del día" bash -c 'sleep 1; printf "\033]2;Otra ventana\007"; sleep 5' >/dev/null 2>&1 &
sleep .5
read -r x y < <(hyprctl clients -j | jq -r '.[0].at | @tsv')
capture_title() {
  grim -g "$((x+105)),$((y-30)) 300x30" "$XDG_RUNTIME_DIR/$1.png"
}
capture_title first
sleep 1
capture_title second
if cmp -s "$XDG_RUNTIME_DIR/first.png" "$XDG_RUNTIME_DIR/second.png"; then
  echo "La barra no cambió al cambiar el título de Foot." >&2
  exit 1
fi
