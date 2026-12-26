"""Archivos locales recientes para Inicio. Ignora URI remotas y archivos privados."""
import json
import os
from pathlib import Path
from urllib.parse import unquote, urlsplit
import xml.etree.ElementTree as ElementTree


def recent(path):
    if not path.is_file() or path.stat().st_size > 8 * 1024 * 1024:
        return []
    try:
        entries = ElementTree.parse(path).findall("bookmark")
    except (ElementTree.ParseError, OSError):
        return []
    result = []
    for entry in sorted(entries, key=lambda node: node.get("modified", ""), reverse=True):
        if entry.find(".//{*}private") is not None:
            continue
        try:
            uri = urlsplit(entry.get("href", ""))
            if uri.scheme != "file" or uri.netloc or not uri.path.startswith("/"):
                continue
            file = Path(unquote(uri.path))
            if file.is_file() and not any(part.startswith(".") for part in file.parts):
                result.append({"name": file.name, "url": file.as_uri()})
        except (ValueError, OSError):
            continue
        if len(result) == 4:
            break
    return result


if __name__ == "__main__":
    print(json.dumps(recent(Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "recently-used.xbel")))
