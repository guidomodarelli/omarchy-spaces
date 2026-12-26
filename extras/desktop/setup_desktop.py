"""Activa los valores de Spaces que aún no tienen una preferencia local."""
import fcntl
import json
import os
from pathlib import Path
import re
import sys
import tempfile
import tomllib

if __package__:
    from .switch_profile import SPACES_WIDGET, bar_widgets, family_layout, place_tools, write_json
else:
    from switch_profile import SPACES_WIDGET, bar_widgets, family_layout, place_tools, write_json

ASSETS = Path(__file__).resolve().parent
TASKBAR = "gmodarelli.taskbar"
MENU = "omarchy-menu.jsonc"


def write_text(path, text):
    """Publica el archivo completo en el mismo sistema de archivos."""
    with tempfile.NamedTemporaryFile(dir=path.parent, mode="w", delete=False) as temporary:
        temporary.write(text)
    os.replace(temporary.name, path)


def glass_settings(original):
    """Completa las tablas simples sin reformatear comentarios ni valores del usuario."""
    template = (ASSETS / "glass.toml").read_text()
    if not original.strip():
        return template
    current = tomllib.loads(original)
    for table, settings in tomllib.loads(template).items():
        existing = current.get(table, {})
        if not isinstance(existing, dict):
            continue
        missing = {key: value for key, value in settings.items() if key not in existing}
        if not missing:
            continue
        lines = "".join(f"{key} = {json.dumps(value)}\n" for key, value in missing.items())
        header = re.search(rf"(?m)^[ \t]*\[[ \t]*{re.escape(table)}[ \t]*\][ \t]*(?:#.*)?$", original)
        if header:
            candidate = original[:header.end()] + "\n" + lines + original[header.end():]
        elif table not in current:
            candidate = original.rstrip() + f"\n\n[{table}]\n" + lines
        else:
            # Las claves punteadas admiten otras claves del mismo tipo.
            candidate = "".join(f"{table}.{line}\n" for line in lines.splitlines()) + original
            try:
                tomllib.loads(candidate)
            except tomllib.TOMLDecodeError:
                print(f"Spaces: se conservó la tabla personalizada [{table}] sin ampliarla.", file=sys.stderr)
                continue
        expected = {**current, table: {**existing, **missing}}
        if tomllib.loads(candidate) != expected:
            raise ValueError(f"No se pudo completar [{table}] sin cambiar preferencias")
        original, current = candidate, expected
    return original


def standard_layout(layout):
    """Ignora únicamente los reemplazos que realiza el instalador de widgets."""
    ignored = [{"id": name} for name in ("omarchy.workspaces", SPACES_WIDGET, TASKBAR)]
    groups = {}
    for group, widgets in layout.items():
        if group != "tray":
            groups[group] = [widget for widget in widgets if widget not in ignored]
    return groups


def configure_layout(config, defaults, profiles):
    settings = json.loads(config.read_text())
    bar = settings["bar"]
    dock = settings.get("dock", {})
    saved = profiles / "personal.json"
    pending = profiles / ".setup-pending"
    previous_layout = {"bar": bar, "dock": dock}
    # Si se interrumpió entre el respaldo y la activación, reanudar solo
    # cuando la barra sigue idéntica a la copia que acabamos de guardar.
    if ((profiles / "family.json").exists()
            or (saved.exists() and (not pending.exists() or json.loads(saved.read_text()) != previous_layout))
            or bar.get("position", "top") != "top"
            or standard_layout(bar["layout"]) != standard_layout(defaults["bar"]["layout"])):
        pending.unlink(missing_ok=True)
        return
    layout = family_layout(bar, dock)
    # Si se instaló solo Spaces, no habilitar un widget de otro plugin.
    if not any(item.get("id") == TASKBAR for item in bar_widgets(bar)):
        layout["bar"]["layout"]["left"] = [{"id": SPACES_WIDGET, "spacesFamily": True}]
    place_tools(layout["bar"])
    for name, previous in (("bar", bar), ("dock", dock)):
        target = layout[name]
        if previous.get("background") == defaults[name].get("background") and not (
                "transparent" in previous or "backdrop" in previous):
            target["background"] = "glassy"
        elif "background" in previous:
            target["background"] = previous["background"]
    for key in ("position", "visibility"):
        if key in dock:
            layout["dock"][key] = dock[key]
    if not saved.exists():
        pending.touch()
        write_json(saved, previous_layout)
    write_json(config, {**settings, **layout})
    pending.unlink(missing_ok=True)


def enable_test_filter(config):
    """Enlaza solo el complemento instalado, sin reemplazar ajustes locales."""
    plugin = config / "omarchy/plugins/gmodarelli.spaces/extras/test-session"
    target = config / "systemd/user/omarchy-crash-watch.service.d/50-spaces.conf"
    if (plugin / "crash-watch.bash").is_file() and (plugin / target.name).is_file():
        target.parent.mkdir(parents=True, exist_ok=True)
        if not target.exists() and not target.is_symlink():
            target.symlink_to(plugin / target.name)


def activate(config, state, omarchy):
    directory = config / "omarchy"
    defaults = omarchy / "config/omarchy"
    shell = directory / "shell.json"
    style = directory / "shell.toml"
    menu = directory / "extensions" / MENU
    original = style.read_text() if style.is_file() and not style.is_symlink() else ""
    updated = glass_settings(original)
    if not shell.is_symlink():
        profiles = state / "omarchy-spaces/profiles"
        profiles.mkdir(mode=0o700, parents=True, exist_ok=True)
        with (profiles / "profiles.lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            configure_layout(shell, json.loads((defaults / "shell.json").read_text()), profiles)
    if original != updated and not style.is_symlink():
        write_text(style, updated)
    menu.parent.mkdir(parents=True, exist_ok=True)
    default_menu = defaults / "extensions" / MENU
    if not menu.is_symlink() and (not menu.exists() or (
            default_menu.is_file() and menu.read_bytes() == default_menu.read_bytes())):
        write_text(menu, (ASSETS / MENU).read_text())
    language = directory / "language"
    if not language.exists() and not language.is_symlink():
        write_text(language, "es-MX\n")
    background = state / "omarchy/current/background"
    waves = omarchy / "themes/catppuccin/backgrounds/2-waves.webp"
    if waves.is_file() and not background.exists() and not background.is_symlink():
        background.parent.mkdir(parents=True, exist_ok=True)
        background.symlink_to(waves)
    enable_test_filter(config)


if __name__ == "__main__":
    try:
        home = Path.home()
        activate(Path(os.getenv("XDG_CONFIG_HOME") or home / ".config"),
                 Path(os.getenv("XDG_STATE_HOME") or home / ".local/state"),
                 Path(os.getenv("OMARCHY_PATH") or "/usr/share/omarchy"))
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
        sys.exit(f"Spaces: no se pudo activar el escritorio. Revisá la configuración de Omarchy. {error}")
