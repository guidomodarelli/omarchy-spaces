#!/usr/bin/env bash
# Se ejecuta dentro del paso omarchy_spaces. La biblioteca depende de la ABI
# exacta de Hyprland y del código de la versión instalada de Omarchy.
build_spaces_titlebars() (
  set -e
  local revision destination source_dir package
  revision=7e901cb8f3e9b5c04fac26ffc36a93f209307521
  destination="${XDG_CACHE_HOME:-$HOME/.cache}/omarchy-spaces/titlebars"
  source_dir=$(mktemp -d) || return 1
  trap 'rm -rf "$source_dir"' EXIT
  for package in cmake make gcc pkgconf git; do
    pacman -Q "$package" >/dev/null 2>&1 || sudo pacman -S --needed --noconfirm "$package" || return 1
  done
  git clone -q --depth 1 --branch v0.7.4 https://github.com/omacom/omarchy-hyprland-titlebars "$source_dir" &&
    [[ $(git -C "$source_dir" rev-parse HEAD) == "$revision" ]] &&
    git -C "$source_dir" apply --unidiff-zero -p0 "$1/extras/titlebars/window-title.patch" &&
    cmake -S "$source_dir" -B "$source_dir/build" &&
    cmake --build "$source_dir/build" -j 3 &&
    mkdir -p "$destination" &&
    install -m755 "$source_dir/build/titlebars.so" "$destination/titlebars.so.new" &&
    mv "$destination/titlebars.so.new" "$destination/titlebars.so" &&
    pacman -Q omarchy-hyprland-titlebars hyprland > "$destination/packages"
)

[[ $(pacman -Q omarchy-hyprland-titlebars 2>/dev/null) == "omarchy-hyprland-titlebars 0.7.4-"* ]] || exit 0
build_spaces_titlebars "$(cd "$(dirname "$0")/../.." && pwd)" || exit 1

# Hyprland mantiene cargada la biblioteca anterior al recargar la configuración.
stock=/usr/lib/omarchy-hyprland-titlebars/titlebars.so
if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} && -f ${XDG_CACHE_HOME:-$HOME/.cache}/omarchy-spaces/titlebars/packages ]]; then
  compositor=$(hyprctl instances -j | jq -r --arg session "$HYPRLAND_INSTANCE_SIGNATURE" '.[] | select(.instance == $session) | .pid')
  if [[ $compositor =~ ^[0-9]+$ ]] && grep -Fq "$stock" "/proc/$compositor/maps"; then
    hyprctl plugin unload "$stock" && hyprctl reload || exit 1
  fi
fi
