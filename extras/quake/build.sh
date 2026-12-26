#!/usr/bin/env bash
# El .so solo es válido para los paquetes de esta máquina. Publicar por
# reemplazo atómico mantiene utilizable la biblioteca anterior durante el build.
set -eu
# En 0.57 la lista interna de superficies solo es accesible durante el
# evento de render. Limitar esta adaptación a la serie que tiene esa API.
[[ $(pacman -Q hyprland) == "hyprland 0.57."* ]] || exit 0
source_dir=$(cd "$(dirname "$0")" && pwd)
destination="${XDG_CACHE_HOME:-$HOME/.cache}/omarchy-spaces/quake"
mkdir -p "$destination"
build=$(mktemp -d "$destination/.build.XXXXXXXX")
trap 'rm -rf -- "$build"' EXIT
pacman -Q hyprland hyprutils > "$build/packages"
flags=$(pkg-config --cflags --libs hyprland hyprgraphics libdrm libinput libudev pixman-1 wayland-server xkbcommon)
# shellcheck disable=SC2086
c++ -std=c++23 -fPIC -fno-access-control -fno-gnu-unique -shared -O2 "$source_dir/corners.cpp" $flags -o "$build/corners.so"
mv -f "$build/corners.so" "$destination/corners.so"
mv -f "$build/packages" "$destination/packages"
