"""Habla con Hyprland por su socket de control (el mismo que usa hyprctl)."""

from __future__ import annotations

import json
import math
import os
import socket
from pathlib import Path
from typing import Mapping

from constants import (
    HYPRLAND_OK_RESPONSE,
    HYPRLAND_SOCKET_TIMEOUT_SECONDS,
    LUA_PINCH_FUNCTION,
    PHASES,
)

# Lo que más se lee de una respuesta; las de dispatch son cortas.
RESPONSE_LIMIT_BYTES = 65536
# Largo máximo de una respuesta inesperada dentro de un mensaje de error.
ERROR_RESPONSE_PREVIEW = 200


class HyprlandUnavailableError(RuntimeError):
    """Hyprland no está corriendo (no hay socket o no acepta conexiones)."""


class HyprlandRequestError(RuntimeError):
    """Hyprland respondió algo distinto de lo esperado a un pedido."""


def control_socket_path(environment: Mapping[str, str] | None = None) -> Path:
    """Ruta del socket de control de la instancia de Hyprland actual.

    Raises:
        HyprlandUnavailableError: Falta XDG_RUNTIME_DIR o
            HYPRLAND_INSTANCE_SIGNATURE (no se corre dentro de Hyprland).
    """
    environment = os.environ if environment is None else environment
    runtime_directory = environment.get("XDG_RUNTIME_DIR")
    signature = environment.get("HYPRLAND_INSTANCE_SIGNATURE")
    if not runtime_directory or not signature:
        missing = [name for name, value in (("XDG_RUNTIME_DIR", runtime_directory),
                                            ("HYPRLAND_INSTANCE_SIGNATURE", signature)) if not value]
        raise HyprlandUnavailableError(
            f"hyprland_client:control_socket_path failed: faltan las variables {', '.join(missing)}; "
            "el servicio tiene que arrancar desde Hyprland (workspace-swipe.lua)")
    return Path(runtime_directory) / "hypr" / signature / ".socket.sock"


def build_pinch_call(phase: str, dx: float, dy: float, time_ms: int, cancelled: bool) -> str:
    """Arma la función Lua que Hyprland ejecuta para una fase del pinch.

    Solo lleva números validados y una fase de una lista fija, así no se puede
    inyectar código en el dispatch.

    Raises:
        ValueError: Fase desconocida o números no finitos.
    """
    if phase not in PHASES:
        raise ValueError(f"hyprland_client:build_pinch_call failed: fase desconocida {phase!r}; se esperaba una de {PHASES}")
    if not (math.isfinite(dx) and math.isfinite(dy)):
        raise ValueError(f"hyprland_client:build_pinch_call failed: delta no finito (dx={dx!r}, dy={dy!r})")
    lua_cancelled = "true" if cancelled else "false"
    return (f"function() {LUA_PINCH_FUNCTION}('{phase}', {dx:.4f}, {dy:.4f}, {int(time_ms)}, {lua_cancelled}) end")


class HyprlandClient:
    """Cliente del socket de control: una conexión por pedido, como hyprctl."""

    def __init__(self, socket_path: Path, timeout_seconds: float = HYPRLAND_SOCKET_TIMEOUT_SECONDS) -> None:
        self._socket_path = socket_path
        self._timeout_seconds = timeout_seconds

    @property
    def socket_path(self) -> Path:
        return self._socket_path

    def is_alive(self) -> bool:
        """Si el socket de Hyprland sigue existiendo."""
        return self._socket_path.exists()

    def request(self, command: str) -> bytes:
        """Manda un comando (por ejemplo "dispatch ...") y devuelve la respuesta.

        Raises:
            HyprlandUnavailableError: El socket no existe o rechaza la conexión.
            HyprlandRequestError: Error de E/S o tiempo agotado durante el pedido.
        """
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
                connection.settimeout(self._timeout_seconds)
                connection.connect(str(self._socket_path))
                connection.sendall(command.encode("utf-8"))
                chunks: list[bytes] = []
                received = 0
                while received < RESPONSE_LIMIT_BYTES:
                    chunk = connection.recv(RESPONSE_LIMIT_BYTES - received)
                    if not chunk:
                        break
                    chunks.append(chunk)
                    received += len(chunk)
                return b"".join(chunks)
        except (FileNotFoundError, ConnectionRefusedError) as error:
            raise HyprlandUnavailableError(
                f"HyprlandClient:request failed: no se pudo conectar a {self._socket_path} ({error.strerror})") from error
        except OSError as error:
            command_name = command.split(" ", 1)[0]
            raise HyprlandRequestError(
                f"HyprlandClient:request failed: comando {command_name} en {self._socket_path}: {error}") from error

    def dispatch(self, expression: str) -> None:
        """Ejecuta un dispatch y exige la respuesta "ok".

        Raises:
            HyprlandUnavailableError, HyprlandRequestError: Ver request.
        """
        response = self.request(f"dispatch {expression}")
        if response.strip() != HYPRLAND_OK_RESPONSE:
            preview = response[:ERROR_RESPONSE_PREVIEW].decode("utf-8", "replace")
            raise HyprlandRequestError(f"HyprlandClient:dispatch failed: Hyprland respondió {preview!r}")

    def send_pinch_phase(self, phase: str, dx: float, dy: float, time_ms: int, cancelled: bool) -> None:
        """Manda una fase del pinch a workspace-swipe.lua."""
        self.dispatch(build_pinch_call(phase, dx, dy, time_ms, cancelled))

    def get_float_option(self, name: str) -> float:
        """Valor numérico de una opción de Hyprland (como hyprctl getoption).

        Raises:
            HyprlandRequestError: La opción no existe o no es numérica.
        """
        response = self.request(f"j/getoption {name}")
        try:
            option = json.loads(response)
            return float(option["float"] if "float" in option else option["int"])
        except (ValueError, KeyError, TypeError) as error:
            preview = response[:ERROR_RESPONSE_PREVIEW].decode("utf-8", "replace")
            raise HyprlandRequestError(
                f"HyprlandClient:get_float_option failed: opción {name}, respuesta {preview!r}") from error
