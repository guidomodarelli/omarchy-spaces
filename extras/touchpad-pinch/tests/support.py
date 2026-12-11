"""Dobles compartidos de los tests: un Hyprland falso por socket Unix real."""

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
    """Servidor Unix que responde como el socket de control de Hyprland.

    Guarda cada pedido recibido en requests. respond decide la respuesta; por
    defecto "ok" a todo.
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
        """Los pedidos de dispatch, sin el prefijo."""
        with self._lock:
            return [request.decode()[len("dispatch "):] for request in self.requests if request.startswith(b"dispatch ")]

    def close(self) -> None:
        self._server.close()
        self._directory.cleanup()
