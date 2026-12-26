#!/bin/bash
# Pruebas automáticas. overview-keyboard.sh se ejecuta en una sesión gráfica.
set -euo pipefail
if [[ ${SPACES_TEST_SESSION:-} != private ]]; then
  bash "$(dirname "$0")/test-session.sh"
  SPACES_NODE=$(node -p process.execPath)
  export SPACES_NODE
  exec bash "$(dirname "$0")/../extras/test-session/run.sh" bash "$0" "$@"
fi
cd "$(dirname "$0")/.."
"${SPACES_NODE:-node}" --test tests/*.test.mjs
for test_file in tests/*_test.lua; do
  lua "$test_file"
done
python3 -m unittest discover -s tests -p 'test_*.py'
(
  # Mantener la cobertura del socket real sin ejecutar Lua en el escritorio del usuario.
  if [[ -S ${SPACES_PARENT_SOCKET:-} ]] && command -v Hyprland >/dev/null; then
    source tests/headless-parent.sh
    echo 'hl.monitor({output="",mode="1280x800@60",position="0x0",scale=1})' > "$XDG_RUNTIME_DIR/hyprland.lua"
    start_compositor
  fi
  python3 -m unittest discover -s extras/touchpad-pinch/tests -p 'test_*.py'
)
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
