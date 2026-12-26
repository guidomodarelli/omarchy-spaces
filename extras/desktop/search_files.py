"""Busca por nombre en carpetas XDG locales, bajo demanda y sin crear un índice."""
from collections import deque
import json
import os
from pathlib import Path
import sys
import time
import unicodedata
from urllib.parse import unquote, urlsplit

MAX_ENTRIES = 8000
MAX_DEPTH = 5
MAX_RESULTS = 8
MAX_SECONDS = 0.15


def normalize(text):
    """Ignora mayúsculas y tildes sin alterar el nombre que se abre."""
    return "".join(letter for letter in unicodedata.normalize("NFD", text.casefold())
                   if not unicodedata.combining(letter))


def local_folder(root, home):
    """Una carpeta XDG puede quedar fuera del hogar a través de un enlace intermedio."""
    if root == home or not root.is_relative_to(home):
        return False
    directory = home
    for component in root.relative_to(home).parts:
        directory /= component
        if component.startswith(".") or directory.is_symlink():
            return False
    return True


def search(query, locations, home):
    """Recorre primero el nivel superior de cada carpeta. XDG usa HOME para desactivarlas."""
    terms = normalize(query).split()
    if len("".join(terms)) < 2:
        return []
    queue = deque()
    for location in locations:
        url = urlsplit(location)
        if url.scheme != "file" or url.netloc:
            continue
        root = Path(unquote(url.path))
        if local_folder(root, home):
            queue.append((root, 0))

    matches = []
    visited = set()
    remaining = MAX_ENTRIES
    deadline = time.monotonic() + MAX_SECONDS
    while queue and remaining and time.monotonic() < deadline:
        directory, depth = queue.popleft()
        if directory in visited:
            continue
        visited.add(directory)
        try:
            with os.scandir(directory) as entries:
                for entry in entries:
                    if remaining <= 0 or time.monotonic() >= deadline:
                        break
                    remaining -= 1
                    if entry.name.startswith(".") or entry.is_symlink() or entry.name == "node_modules":
                        continue
                    folder = entry.is_dir(follow_symlinks=False)
                    if folder and depth < MAX_DEPTH:
                        queue.append((Path(entry.path), depth + 1))
                    if not folder and (not entry.is_file(follow_symlinks=False) or entry.name.endswith(".desktop")):
                        continue
                    name = normalize(entry.name)
                    if all(term in name for term in terms):
                        path = Path(entry.path)
                        matches.append((not name.startswith(terms[0]), name, path, folder))
        except OSError:
            # Una carpeta ausente o sin acceso no impide buscar en las demás.
            continue
    return [{"name": path.name, "kind": "folder" if folder else "file",
             "url": path.as_uri(), "parent": str(path.parent.relative_to(home))}
            for _, _, path, folder in sorted(matches)[:MAX_RESULTS]]


if __name__ == "__main__":
    request = json.loads(sys.stdin.readline())
    print(json.dumps(search(request["query"], request["locations"], Path.home())))
