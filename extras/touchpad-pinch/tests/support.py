"""Test doubles shared across tests: a fake Hyprland over a real Unix socket."""

from __future__ import annotations

import socket
import sys
import tempfile
import threading
from pathlib import Path
from typing import Callable

SERVICE_DIRECTORY = Path(__file__).resolve().parent.parent
if str(SERVICE_DIRECTORY) not in sys.path:
    sys.path.insert(0, str(SERVICE_DIRECTORY))


class FakeHyprlandSocket:
    """Unix server that answers like Hyprland's control socket.

    Stores every request received in requests. respond decides the response;
    by default "ok" to everything.
    """

    def __init__(self, respond: Callable[[bytes], bytes] | None = None) -> None:
        self._directory = tempfile.TemporaryDirectory(prefix="fake-hyprland-")
        self.path = Path(self._directory.name) / ".socket.sock"
        self.requests: list[bytes] = []
        self._respond = respond or (lambda _request: b"ok")
        self._server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self._server.bind(str(self.path))
        self._server.listen(16)
        self._lock = threading.Lock()
        self._thread = threading.Thread(target=self._serve, daemon=True)
        self._thread.start()

    def _serve(self) -> None:
        while True:
            try:
                connection, _ = self._server.accept()
            except OSError:
                return
            with connection:
                request = connection.recv(65536)
                with self._lock:
                    self.requests.append(request)
                connection.sendall(self._respond(request))

    def dispatches(self) -> list[str]:
        """The dispatch requests, without the prefix."""
        with self._lock:
            return [request.decode()[len("dispatch "):] for request in self.requests if request.startswith(b"dispatch ")]

    def close(self) -> None:
        self._server.close()
        self._directory.cleanup()
