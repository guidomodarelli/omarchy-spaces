"""Actualiza los lanzadores de Omarchy y conserva sus acciones personalizadas."""

import argparse
import hashlib
import os
from pathlib import Path
import re
from tempfile import NamedTemporaryFile

MODE = "X-Omarchy-Dock-Click=new"
CLAUDE = "com.anthropic.Claude.desktop"
FOLIO = "folio.desktop"
FOLIO_LAUNCHER = Path("system-config/folio-scroll/folio")
FOLIO_EXEC = re.compile(r"(?m)^Exec=(?:(?:/usr/bin/)?folio|/[a-zA-Z0-9_./+-]+/"
                        + re.escape(str(FOLIO_LAUNCHER)) + r") %U$")
MARKER = "# system-config dock sha256="
ENTRY = re.compile(r"(?ms)^\[Desktop Entry\]\n.*?(?=^\[|\Z)")


def configure(name, content, folio_launcher, *, folio_only=False):
    """Conserva acciones y argumentos de enlaces, incluso cuando Claude regenera el archivo."""
    section = ENTRY.search(content)
    if not section:
        return content
    block = section.group()
    if re.search(r"(?m)^(Hidden|NoDisplay)=true$|^Type=(?!Application$)", block):
        return content
    if name == FOLIO:
        if os.access(folio_launcher, os.X_OK):
            block = FOLIO_EXEC.sub(lambda match: f"Exec={folio_launcher} %U", block)
        else:
            # Recuperar el comando de origen si se quitó el complemento después
            # de personalizar un lanzador que antes era una copia administrada.
            block = FOLIO_EXEC.sub(lambda match: "Exec=folio %U" if str(FOLIO_LAUNCHER) in match[0] else match[0], block)
    if folio_only:
        return content[:section.start()] + block + content[section.end():]
    if name == CLAUDE:
        launcher = Path(__file__).absolute().with_name("claude-window.sh")
        block = re.sub(r'(?m)^Exec=(?:claude-desktop|"[^"]*/claude-window\.sh") %U$',
                       lambda match: f'Exec="{launcher}" %U', block)
    if re.search(r"(?m)^X-Omarchy-Dock-Click=", block):
        block = re.sub(r"(?m)^X-Omarchy-Dock-Click=.*$", MODE, block)
    else:
        block = block.replace("[Desktop Entry]\n", f"[Desktop Entry]\n{MODE}\n", 1)
    return content[:section.start()] + block + content[section.end():]


def digest(content):
    return hashlib.sha256(content.encode()).hexdigest()


def sync(local, sources, *, folio_only=False):
    """Actualiza o retira solo las copias generadas que nadie editó después."""
    local.mkdir(parents=True, exist_ok=True)
    folio_launcher = local.parent / FOLIO_LAUNCHER
    pattern = FOLIO if folio_only else "*.desktop"
    originals = {}
    for source in sources:
        for path in source.glob(pattern):
            originals.setdefault(path.name, path)
    for name in originals.keys() | {path.name for path in local.glob(pattern)}:
        target = local / name
        if target.is_symlink():
            continue
        current = target.read_text() if target.exists() else None
        header, _, body = (current or "").partition("\n")
        managed = header == MARKER + digest(body)
        if current is None or managed:
            original = originals.get(name)
            content = original.read_text() if original else ""
            updated = configure(name, content, folio_launcher, folio_only=folio_only)
            if updated == content:
                if managed:
                    target.unlink()
                continue
            updated = MARKER + digest(updated) + "\n" + updated
        else:
            updated = configure(name, current, folio_launcher, folio_only=folio_only)
        if updated != current:
            with NamedTemporaryFile("w", dir=local, delete=False) as temporary:
                temporary.write(updated)
            if current is not None:
                os.chmod(temporary.name, target.stat().st_mode & 0o777)
            os.replace(temporary.name, target)


def refresh(folio_only=False):
    directories = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
    data = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
    sync(data / "applications",
         [Path(directory) / "applications" for directory in directories.split(":") if directory], folio_only=folio_only)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--folio-only", action="store_true", help="Actualizar solo Folio sin cambiar los clics del dock.")
    refresh(folio_only=parser.parse_args().folio_only)
