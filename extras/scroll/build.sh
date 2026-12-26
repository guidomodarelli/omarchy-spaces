#!/usr/bin/env bash
# El servicio lo ejecuta fuera del hilo de la interfaz. La caché solo contiene
# artefactos reconstruibles para la versión de Qt y las fuentes instaladas.
set -euo pipefail
cd "$(dirname "$0")"
destination="${XDG_CACHE_HOME:-$HOME/.cache}/omarchy-spaces/scroll"
mkdir -p "$destination/module"
exec 9>"$destination/build.lock"
flock 9
version=$(pkg-config --modversion Qt6Quick)
revision=$(sha256sum scroll.cpp scroll-curve.h build.sh)
signature="$version $revision"
if [[ -s "$destination/module/libspacesscroll.so" && -s "$destination/module/qmldir" &&
      -s "$destination/Enable.qml" && -f "$destination/version" && $(<"$destination/version") == "$signature" ]]; then
  exit 0
fi

build=$(mktemp -d "$destination/.build.XXXXXXXX")
trap 'rm -rf -- "$build"' EXIT
read -r -a cflags <<<"$(pkg-config --cflags Qt6Quick)"
read -r -a libraries <<<"$(pkg-config --libs Qt6Quick)"
"$(pkg-config --variable=libexecdir Qt6Core)/moc" "${cflags[@]}" scroll.cpp -o "$build/scroll.moc"
c++ -std=c++20 -O2 -Wall -Wextra -fPIC -shared -I"$build" "${cflags[@]}" scroll.cpp "${libraries[@]}" -o "$build/libspacesscroll.so"
printf 'module Spaces.Scroll\nplugin spacesscroll\n' > "$build/qmldir"
printf 'import "module"\nScrollAcceleration { property PanelObserver panels: PanelObserver {} }\n' > "$build/Enable.qml"
printf '%s\n' "$signature" > "$build/version"
mv -f "$build/libspacesscroll.so" "$build/qmldir" "$destination/module/"
mv -f "$build/Enable.qml" "$build/version" "$destination/"
