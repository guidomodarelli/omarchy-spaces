#!/bin/bash
# Pruebas automáticas. overview-keyboard.sh se ejecuta en una sesión gráfica.
set -euo pipefail
cd "$(dirname "$0")/.."
node --test tests/*.test.mjs
for test_file in tests/*_test.lua; do
  lua "$test_file"
done
python3 -m unittest discover -s tests -p 'test_*.py'
python3 -m unittest discover -s extras/touchpad-pinch/tests -p 'test_*.py'
if command -v c++ >/dev/null; then
  (
    build=$(mktemp -d)
    trap 'rm -rf -- "$build"' EXIT
    c++ -std=c++20 -Wall -Wextra -Werror tests/scroll-curve.cpp -o "$build/scroll-curve"
    "$build/scroll-curve"
  )
fi
qml_runner=$(command -v qmltestrunner || printf '%s' /usr/lib/qt6/bin/qmltestrunner)
QT_QPA_PLATFORM=offscreen "$qml_runner" -input tests
if command -v qs >/dev/null && command -v jq >/dev/null; then
  bash tests/snap-storage.sh
fi
if command -v qs >/dev/null && command -v sway >/dev/null && [[ -d ${OMARCHY_PATH:-/usr/share/omarchy}/shell/Commons ]]; then
  bash tests/wayland-session.sh
fi
