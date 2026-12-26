#!/usr/bin/env bash
# PanelWindow necesita el protocolo de capas de Wayland. Ejecutar el plugin
# completo en un Sway privado, sin conexión a las ventanas de la sesión real.
set -euo pipefail
if [[ ${SPACES_TEST_SESSION:-} != private ]]; then
  exec bash "$(dirname "$0")/../extras/test-session/run.sh" bash "$0" "$@"
fi
cd "$(dirname "$0")/.."
temporary=$(mktemp -d)
cleanup() {
  if [[ -n ${keyboard:-} ]]; then
    kill "$keyboard" 2>/dev/null || true
    wait "$keyboard" || true
  fi
  if [[ -n ${compositor:-} ]]; then
    kill "$compositor" 2>/dev/null || true
    wait "$compositor" || true
  fi
  rm -rf -- "$temporary"
}
trap cleanup EXIT
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE SWAYSOCK I3SOCK
export HOME="$temporary/home" XDG_RUNTIME_DIR="$temporary" XDG_STATE_HOME="$temporary/state"
export XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache" XDG_DATA_HOME="$HOME/.local/share"
export QT_QPA_PLATFORM=wayland QT_QPA_PLATFORMTHEME=generic QT_QUICK_BACKEND=software
export WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman
export OMARCHY_PATH="${OMARCHY_PATH:-/usr/share/omarchy}"
ln -s "$PWD" "$temporary/Plugin"
ln -s "$OMARCHY_PATH"/shell/{Commons,Ui,services,plugins} "$temporary/"
cp tests/snap-session.qml "$temporary/shell.qml"
echo 'output * mode 1600x960' > "$temporary/sway.conf"
sway --unsupported-gpu -c "$temporary/sway.conf" > "$temporary/sway.log" 2>&1 &
compositor=$!
export WAYLAND_DISPLAY=wayland-1
for attempt in {1..100}; do
  [[ -S $temporary/$WAYLAND_DISPLAY ]] && break
  kill -0 "$compositor" 2>/dev/null || break
  sleep .025
done
if [[ ! -S $temporary/$WAYLAND_DISPLAY ]] || ! timeout 10 qs -p "$temporary/shell.qml" > "$temporary/test.log" 2>&1 ||
    ! grep -q 'Interrupciones de Spaces verificadas' "$temporary/test.log"; then
  tail -n 35 "$temporary/"*.log >&2
  exit 1
fi

# Una lista XDG propia hace reproducible el paso entre categorías sin leer
# aplicaciones ni archivos recientes del usuario.
export XDG_DATA_DIRS="$temporary/share"
mkdir -p "$XDG_DATA_DIRS/applications" "$HOME/.config/omarchy/plugins"
ln -s "$PWD" "$HOME/.config/omarchy/plugins/gmodarelli.spaces"
cat > "$temporary/argumentos" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$XDG_RUNTIME_DIR/teclado"
SH
chmod +x "$temporary/argumentos"
for i in {1..73}; do
  if (( i <= 6 )); then category=Network
  elif (( i <= 19 )); then category=Office
  elif (( i <= 32 )); then category=Audio
  elif (( i <= 33 )); then category=Game
  else category=Utility
  fi
  launch=true
  if (( i == 2 )); then launch="\"$temporary/argumentos\" %c %i %k https://example.test/a%%20b %U"; fi
  printf '[Desktop Entry]\nType=Application\nName=App %02d\nIcon=/usr/share/icons/hicolor/48x48/apps/omarchy-browser.png\nExec=%s\nCategories=%s;\n' \
    "$i" "$launch" "$category" > "$XDG_DATA_DIRS/applications/test-$i.desktop"
done
# El favorito se instala durante la búsqueda. Las aplicaciones de prueba
# dejan constancia de cuál se ejecutó en el escritorio aislado.
printf '[Desktop Entry]\nType=Application\nName=App 00\nIcon=folder\nExec=touch "%s"\n' \
  "$temporary/abierta" > "$XDG_DATA_DIRS/folio.desktop"
cp "$XDG_DATA_DIRS/applications/test-2.desktop" "$XDG_DATA_DIRS/original.desktop"
printf '[Desktop Entry]\nType=Application\nName=Otra\nIcon=folder\nExec=touch "%s"\n' \
  "$temporary/equivocada" > "$XDG_DATA_DIRS/reemplazo.desktop"
if command -v foot >/dev/null && command -v xdg-terminal-exec >/dev/null; then
  mkdir -p "$XDG_CONFIG_HOME"
  printf 'test-73.desktop\n' > "$XDG_CONFIG_HOME/xdg-terminals.list"
  printf '[Desktop Entry]\nType=Application\nName=App 73\nExec=foot\nCategories=Utility;TerminalEmulator;\n' \
    > "$XDG_DATA_DIRS/applications/test-73.desktop"
  printf '#!/usr/bin/env bash\n[[ -t 0 ]] && touch "$XDG_RUNTIME_DIR/terminal"\n' > "$temporary/detectar-terminal"
  chmod +x "$temporary/detectar-terminal"
  printf '[Desktop Entry]\nType=Application\nName=App 03\nTerminal=true\nExec="%s" %%F\nCategories=Network;\n' \
    "$temporary/detectar-terminal" > "$XDG_DATA_DIRS/applications/test-3.desktop"
fi
cp tests/start-menu.qml "$temporary/shell.qml"
if ! timeout -k 1 12 qs -p "$temporary/shell.qml" > "$temporary/menu.log" 2>&1 ||
    ! grep -q 'Cierre de Inicio verificado' "$temporary/menu.log" ||
    ! grep -q 'Interrupciones de Inicio verificadas' "$temporary/menu.log" ||
    ! grep -q 'Cambios de escritorio verificados' "$temporary/menu.log" ||
    ! grep -q 'Navegación de Inicio verificada' "$temporary/menu.log" ||
    ! grep -q 'Reapertura de Inicio verificada' "$temporary/menu.log" ||
    ! grep -q 'Reemplazo de aplicación verificado' "$temporary/menu.log" ||
    grep -q 'Binding loop detected' "$temporary/menu.log"; then
  echo "Inicio no completó las pruebas de desplazamiento y cierre en Wayland." >&2
  tail -n 35 "$temporary/menu.log" >&2
  exit 1
fi
for attempt in {1..50}; do
  [[ -e $temporary/abierta && -e $temporary/teclado && ( ! -x $temporary/detectar-terminal || -e $temporary/terminal ) ]] && break
  sleep .04
done
[[ -e $temporary/abierta ]] || { echo "Inicio no abrió el favorito instalado durante la búsqueda." >&2; exit 1; }
[[ -e $temporary/teclado ]] || { echo "Enter no abrió la aplicación elegida con las flechas." >&2; exit 1; }
printf '%s\n' 'App 02' --icon /usr/share/icons/hicolor/48x48/apps/omarchy-browser.png \
  "$XDG_DATA_DIRS/applications/test-2.desktop" 'https://example.test/a%20b' | diff -u - "$temporary/teclado"
[[ ! -e $temporary/equivocada ]] || { echo "Inicio abrió una aplicación que cambió durante la búsqueda." >&2; exit 1; }
[[ ! -x $temporary/detectar-terminal || -e $temporary/terminal ]] || { echo "Inicio abrió la aplicación de consola sin terminal." >&2; exit 1; }

# Probar un acceso con un ejecutable disponible que requiere otra dependencia.
# GIO debe rechazarlo aunque Quickshell ya lo haya incluido en el catálogo.
printf '[Desktop Entry]\nType=Application\nName=Falta un programa\nTryExec=%s\nExec=true\n' \
  "$temporary/no-instalado" > "$XDG_DATA_DIRS/applications/incompleta.desktop"
result=0
python3 extras/desktop/launch.py <<'JSON' || result=$?
{"id":"incompleta","execString":"true","noDisplay":false,"workingDirectory":"","runInTerminal":false}
JSON
[[ $result == 1 ]] || { echo "Inicio ignoró la dependencia TryExec del acceso." >&2; exit 1; }

if command -v wtype >/dev/null && command -v c++ >/dev/null && pkg-config --exists Qt6Quick; then
  mkdir -p "$HOME/.config/omarchy/extensions"
  ln -s "$PWD/extras/desktop/omarchy-menu.jsonc" "$HOME/.config/omarchy/extensions/omarchy-menu.jsonc"
  # La ventana del menú necesita un teclado Wayland para adquirir el foco.
  # Registrar uno sin pulsar teclas en el compositor privado.
  wtype -s 30000 &
  keyboard=$!
  mkdir -p "$HOME/Documents"
  touch "$HOME/Documents/"{"Cálculos de enero.ods","2024-01-15 informe.pdf","2+4.txt","<b>texto.txt"}
  cp extras/desktop/glass.toml "$HOME/.config/omarchy/shell.toml"
  cp tests/search-panel.qml "$temporary/shell.qml"
  if ! timeout -k 1 15 qs -p "$temporary/shell.qml" > "$temporary/search.log" 2>&1 ||
      ! grep -q 'Búsqueda y reapertura verificadas' "$temporary/search.log" ||
      ! grep -q 'Centrado horizontal verificado' "$temporary/search.log" ||
      ! grep -q 'Cesión del teclado verificada' "$temporary/search.log" ||
      ! grep -q 'Interrupciones de Buscar verificadas' "$temporary/search.log" ||
      grep -Eq 'Binding loop detected|ReferenceError|TypeError' "$temporary/search.log"; then
    echo "Buscar no completó las pruebas de entrada y cierre en Wayland." >&2
    tail -n 40 "$temporary/search.log" >&2
    exit 1
  fi
  cp tests/scroll-session.qml "$temporary/shell.qml"
  if ! timeout -k 1 25 qs -p "$temporary/shell.qml" > "$temporary/scroll.log" 2>&1 ||
      ! grep -q 'Cierre de aviso verificado' "$temporary/scroll.log" ||
      ! grep -q 'Cambio de lista verificado' "$temporary/scroll.log" ||
      ! grep -q 'Desplazamiento del menú verificado' "$temporary/scroll.log" ||
      grep -q 'Binding loop detected' "$temporary/scroll.log"; then
    echo "No se verificó la aceleración de listas en la sesión privada de Omarchy." >&2
    tail -n 35 "$temporary/scroll.log" >&2
    exit 1
  fi
fi
