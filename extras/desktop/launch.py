"""Abrir el mismo acceso que se eligió en Inicio o Buscar, incluso al reindexar."""

import json
import sys

from gi.repository import GioUnix, GLib


def launch(selected):
    """Validar y abrir una sola entrada de GIO, sin volver a resolver su id."""
    try:
        app = GioUnix.DesktopAppInfo.new(selected["id"] + ".desktop")
    except TypeError:
        # El constructor devuelve NULL si se eliminó el archivo o falta TryExec.
        return False

    # La notificación de cambio de Quickshell puede llegar después del clic.
    # Comparar el destino, sin depender de cómo cada biblioteca traduce Name.
    if (app.get_is_hidden() or app.get_nodisplay() != selected["noDisplay"]
            or (app.get_string("Exec") or "") != selected["execString"]
            or (app.get_string("Path") or "") != selected["workingDirectory"]
            or app.get_boolean("Terminal") != selected["runInTerminal"]):
        return False
    # GIO resuelve Terminal, la activación por D-Bus y los códigos de Exec.
    # La aplicación sobrevive al proceso de Quickshell que abrió las tuberías.
    # Si hereda esas salidas, su primera escritura puede terminarla con SIGPIPE.
    flags = GLib.SpawnFlags.SEARCH_PATH | GLib.SpawnFlags.STDOUT_TO_DEV_NULL | GLib.SpawnFlags.STDERR_TO_DEV_NULL
    return app.launch_uris_as_manager([], None, flags)


if __name__ == "__main__":
    try:
        sys.exit(0 if launch(json.load(sys.stdin)) else 1)
    except GLib.Error as error:
        # Evitar que los argumentos del lanzador terminen en el registro.
        print(f"Spaces launch: GIO no pudo iniciar la aplicación ({error.domain}, {error.code})", file=sys.stderr)
        sys.exit(2)
