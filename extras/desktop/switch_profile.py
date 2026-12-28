"""Alterna solo la barra y el dock, dejando intactos los demás ajustes."""
import fcntl
import json
import os
from pathlib import Path
import subprocess
import tempfile


SPACES_WIDGET = "gmodarelli.spaces"
CLOCK_WIDGET = "omarchy.clock"
CLOCK_FORMAT = "dddd d MMM HH:mm"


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


def is_family(bar):
    """Indica si la barra activa es la del perfil Familiar."""
    return any(widget.get("spacesFamily") for widget in bar_widgets(bar))


def family_layout(bar, dock):
    """Diseño inicial compartido por el selector y la instalación."""
    widgets = ["omarchy.tray", "omarchy.indicators", "omarchy.keyboard-layout",
               "omarchy.bluetooth", "omarchy.network", "omarchy.audio", "omarchy.power"]
    right = [{"id": name} for name in widgets]
    right += [{"id": SPACES_WIDGET, "spacesTools": True}, {"id": CLOCK_WIDGET, "format": CLOCK_FORMAT}]
    return {"bar": {**bar, "position": "top", "background": "none", "layout": {
        "left": [{"id": SPACES_WIDGET, "spacesFamily": True},
                 {"id": "gmodarelli.taskbar"}], "center": [], "centerBegin": [],
        "centerEnd": [], "right": right, "tray": bar["layout"].get("tray", [])}},
        "dock": {**dock, "position": "bottom", "visibility": "first-app"}}


def switch(config, state):
    """Conserva el último diseño de cada perfil, incluidas las aplicaciones fijadas."""
    state.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (state / "profiles.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        settings = json.loads(config.read_text())
        bar = settings["bar"]
        family = is_family(bar)
        current, other = ("family", "personal") if family else ("personal", "family")
        saved = state / (other + ".json")
        if saved.exists():
            layout = json.loads(saved.read_text())
        elif family:
            raise FileNotFoundError("Falta el diseño personal guardado")
        else:
            layout = family_layout(bar, settings["dock"])
        write_json(state / (current + ".json"), {"bar": bar, "dock": settings["dock"]})
        write_json(config, {**settings, "bar": layout["bar"], "dock": layout["dock"]})


if __name__ == "__main__":
    home = Path.home()
    switch((home / ".config/omarchy/shell.json").resolve(),
           Path(os.environ.get("XDG_STATE_HOME") or home / ".local/state") / "omarchy-spaces/profiles")
    subprocess.run(["hyprctl", "reload"], check=True)
