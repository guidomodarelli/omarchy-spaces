#!/usr/bin/env bash
# El .so solo es válido para los paquetes de esta máquina. Publicar por
# reemplazo atómico mantiene utilizable la biblioteca anterior durante el build.
set -eu
source_dir=$(cd "$(dirname "$0")" && pwd)
destination="${XDG_CACHE_HOME:-$HOME/.cache}/omarchy-spaces/snap"
mkdir -p "$destination"
build=$(mktemp -d "$destination/.build.XXXXXXXX")
trap 'rm -rf -- "$build"' EXIT
pacman -Q hyprland hyprutils > "$build/packages"
flags=$(pkg-config --cflags --libs hyprland hyprgraphics libdrm libinput libudev pixman-1 wayland-server xkbcommon)
# shellcheck disable=SC2086
c++ -std=c++23 -fPIC -fno-gnu-unique -shared -O2 "$source_dir/drag.cpp" $flags -o "$build/observer.so"
mv -f "$build/observer.so" "$destination/observer.so"
mv -f "$build/packages" "$destination/packages"
