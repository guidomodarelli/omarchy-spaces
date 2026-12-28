#!/usr/bin/env bash
# Compila el complemento de desplazamiento de Folio, lo prueba en el Folio
# instalado y recién entonces reemplaza la copia del usuario.
set -euo pipefail
source_dir=$(cd "$(dirname "$0")" && pwd)
data="${XDG_DATA_HOME:-$HOME/.local/share}"
# xdg-mime descarta los Exec que tienen comillas.
if [[ $data != /* || $data == *[!a-zA-Z0-9_./+-]* ]]; then
  echo "Folio necesita que XDG_DATA_HOME sea una ruta absoluta, sin espacios ni caracteres especiales." >&2
  exit 1
fi
# Los lanzadores ya instalados apuntan a esta carpeta.
destination="$data/system-config/folio-scroll"
service="$data/dbus-1/services/org.freedesktop.FileManager1.service"
folio_service=/usr/share/dbus-1/services/org.omarchy.folio.FileManager1.service
mkdir -p "$destination/generic"
build=$(mktemp -d "$destination/.build.XXXXXXXX")
trap 'rm -rf -- "$build"' EXIT
if ! cmake -S "$source_dir" -B "$build" -DCMAKE_BUILD_TYPE=Release || ! cmake --build "$build" --parallel 2; then
  echo "No se pudo compilar el complemento de Folio. Revisá la salida de CMake y las dependencias de Qt." >&2
  exit 1
fi
if ! ctest --test-dir "$build" --output-on-failure -j 3; then
  echo "Falló la prueba de desplazamiento en el Folio instalado. Se conservó la instalación anterior." >&2
  exit 1
fi
for artifact in generic/libfolio-scroll.so folio; do
  mv -f -- "$build/$artifact" "$destination/$artifact"
done
# Abrir la carpeta contenedora desde otra app. Respetar otros manejadores.
if [[ ! -e $service && ! -L $service ]] &&
   grep -Fxqs 'Exec=/usr/bin/folio --file-manager-service' "$folio_service"; then
  mkdir -p "${service%/*}"
  printf '[D-BUS Service]\nName=org.freedesktop.FileManager1\nExec=%s/folio --file-manager-service\n' "$destination" > "$build/service"
  mv -n -- "$build/service" "$service"
fi
