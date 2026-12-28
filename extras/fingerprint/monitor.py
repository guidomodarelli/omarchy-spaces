"""Aviso local de lectura. Solo PAM y sudo intervienen en la autenticación."""

import logging
import os
from pathlib import Path
import re
import subprocess
import time
import tomllib

from gi.repository import Gio, GLib

DBUS = "org.freedesktop.DBus"
FPRINT = "net.reactivated.Fprint"
DEVICE = FPRINT + ".Device"
# La señal de fprintd no identifica al cliente. Acotar la correlación al inicio de PAM.
CONNECTION_WINDOW = 3
MAX_VISIBLE_SECONDS = 35
THEME = Path.home() / ".local/state/omarchy/current/theme/colors.toml"
PANEL = Path(__file__).with_name("shell.qml")


def sudo_label(process, uid):
    """Omitir sesiones remotas, procesos sin terminal y argumentos privados."""
    status = (process / "status").read_text().splitlines()
    identities = next(line.split()[1:3] for line in status if line.startswith("Uid:"))
    if identities != [str(uid), "0"] or (process / "comm").read_text().strip() != "sudo":
        return None
    if f"/user@{uid}.service/" not in (process / "cgroup").read_text():
        return None
    terminal = int((process / "stat").read_text().rsplit(")", 1)[1].split()[4])
    if not terminal:
        return None
    arguments = (process / "cmdline").read_bytes().split(b"\0")[1:]
    if arguments[:2] == [b"-S", b"-p"] and arguments[3:] == [b"-v", b""]:
        return None
    return program_label([os.fsdecode(argument) for argument in arguments])


def program_label(arguments):
    """Mostrar solo el ejecutable, nunca argumentos ni asignaciones."""
    for argument in arguments:
        if argument in ("-k", "--reset-timestamp", "--"):
            continue
        if argument.startswith("-") or "=" in argument:
            break
        program = argument.rsplit("/", 1)[-1]
        if re.fullmatch(r"[a-zA-Z0-9_][a-zA-Z0-9_.+-]{0,47}", program):
            return f"sudo {program}"
        break
    return "sudo"


def palette():
    try:
        colors = tomllib.loads(THEME.read_text())
    except (OSError, ValueError) as error:
        logging.warning("No se pudo leer el tema %s, se usa la paleta predeterminada: %s", THEME, error)
        return {}
    return {f"PANEL_{key.upper()}": value for key, value in colors.items()
            if key in ("background", "foreground", "accent")
            and isinstance(value, str) and re.fullmatch("#[0-9a-fA-F]{6}", value)}


class Monitor:
    """Correlaciona señales públicas con conexiones recientes, sin leer mensajes privados."""

    def __init__(self, bus):
        self.bus = bus
        self.recent = {}
        self.panel = self.connection = self.device = self.timer = None
        bus.signal_subscribe(DBUS, DBUS, "NameOwnerChanged", "/org/freedesktop/DBus",
                             None, Gio.DBusSignalFlags.NONE, self.owner_changed)
        bus.signal_subscribe(FPRINT, DEVICE, None, None, None,
                             Gio.DBusSignalFlags.NONE, self.verification)

    def owner_changed(self, bus, sender, path, interface, member, parameters):
        name, previous, current = parameters.unpack()
        if name == FPRINT and previous:
            self.close()
        if not name.startswith(":"):
            return
        if current:
            self.recent[name] = time.monotonic()
        else:
            self.recent.pop(name, None)
            if name == self.connection:
                self.close()

    def candidates(self):
        now = time.monotonic()
        for name, started in list(self.recent.items()):
            if now - started > CONNECTION_WINDOW:
                self.recent.pop(name)
                continue
            try:
                result = self.bus.call_sync(DBUS, "/org/freedesktop/DBus", DBUS,
                    "GetConnectionUnixProcessID", GLib.Variant("(s)", (name,)),
                    None, Gio.DBusCallFlags.NONE, 250, None)
                label = sudo_label(Path("/proc") / str(result.unpack()[0]), os.getuid())
            except (GLib.Error, OSError, ValueError, StopIteration, IndexError) as error:
                logging.debug("Conexión %s no disponible para el aviso de sudo: %s", name, error)
                continue
            if label:
                yield name, label

    def verification(self, bus, sender, path, interface, member, parameters):
        if member == "VerifyStatus" and path == self.device:
            if parameters.unpack()[1]:
                self.close()
        elif member == "VerifyFingerSelected":
            self.close()
            matches = list(self.candidates())
            self.recent.clear()
            if len(matches) != 1:
                return
            self.connection, label = matches[0]
            self.device = path
            self.panel = subprocess.Popen(["/usr/bin/qs", "-p", str(PANEL)],
                env={**os.environ, **palette(), "PANEL_COMMAND": label})
            self.timer = GLib.timeout_add_seconds(MAX_VISIBLE_SECONDS, self.expire)

    def expire(self):
        self.timer = None
        self.close()
        return GLib.SOURCE_REMOVE

    def close(self):
        if self.timer:
            GLib.source_remove(self.timer)
        if self.panel:
            self.panel.terminate()
            try:
                self.panel.wait(timeout=1)
            except subprocess.TimeoutExpired:
                self.panel.kill()
                self.panel.wait()
        self.panel = self.connection = self.device = self.timer = None


if __name__ == "__main__":
    monitor = Monitor(Gio.bus_get_sync(Gio.BusType.SYSTEM))
    GLib.MainLoop().run()
