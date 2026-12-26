"""Alterna solo la barra y el dock, dejando intactos los demás ajustes."""
import fcntl
import json
import os
from pathlib import Path
import subprocess
import tempfile


CLOCK_WIDGET = "omarchy.clock"
CLOCK_FORMAT = "dddd d MMM HH:mm"
PREVIOUS_FAMILY_CLOCK_FORMAT = "HH:mm   dd/MM"


def write_json(path, value):
    """Reemplazo atómico para que Quickshell nunca lea un archivo a medias."""
    with tempfile.NamedTemporaryFile(dir=path.parent, mode="w", delete=False) as temporary:
        json.dump(value, temporary, ensure_ascii=False, indent=2)
        temporary.write("\n")
    os.replace(temporary.name, path)


def bar_widgets(bar):
    """Recorre los widgets de todas las secciones, incluso si se movieron."""
    for group in bar["layout"].values():
        if isinstance(group, list):
            yield from (widget for widget in group if isinstance(widget, dict))


def switch(config, state):
    """Conserva el último diseño de cada perfil, incluidas las aplicaciones fijadas."""
    state.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (state / "profiles.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        settings = json.loads(config.read_text())
        bar = settings["bar"]
        family = any(widget.get("spacesFamily") for widget in bar_widgets(bar))
        current, other = ("family", "personal") if family else ("personal", "family")
        saved = state / (other + ".json")
        if saved.exists():
            layout = json.loads(saved.read_text())
            # Actualizar solo el formato que Spaces instalaba en Familiar.
            if other == "family":
                for widget in bar_widgets(layout["bar"]):
                    if widget.get("id") == CLOCK_WIDGET and widget.get("format") == PREVIOUS_FAMILY_CLOCK_FORMAT:
                        widget["format"] = CLOCK_FORMAT
        elif family:
            raise FileNotFoundError("Falta el diseño personal guardado")
        else:
            widgets = ["omarchy.tray", "omarchy.indicators", "omarchy.keyboard-layout",
                       "omarchy.bluetooth", "omarchy.network", "omarchy.audio", "omarchy.power"]
            right = [{"id": name} for name in widgets]
            right.append({"id": CLOCK_WIDGET, "format": CLOCK_FORMAT})
            layout = {"bar": {**bar, "position": "top", "background": "none", "layout": {
                "left": [{"id": "gmodarelli.spaces", "spacesFamily": True},
                         {"id": "gmodarelli.taskbar"}], "center": [], "centerBegin": [],
                "centerEnd": [], "right": right, "tray": bar["layout"].get("tray", [])}},
                "dock": {**settings["dock"], "position": "bottom", "visibility": "first-app"}}
        write_json(state / (current + ".json"), {"bar": bar, "dock": settings["dock"]})
        write_json(config, {**settings, "bar": layout["bar"], "dock": layout["dock"]})


if __name__ == "__main__":
    home = Path.home()
    switch((home / ".config/omarchy/shell.json").resolve(),
           Path(os.environ.get("XDG_STATE_HOME") or home / ".local/state") / "omarchy-spaces/profiles")
    subprocess.run(["hyprctl", "reload"], check=True)
