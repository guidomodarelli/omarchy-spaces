"""Talks to Hyprland over its control socket (the one hyprctl uses)."""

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

# The most that is read from a response; dispatch responses are short.
RESPONSE_LIMIT_BYTES = 65536
# Maximum length of an unexpected response inside an error message.
ERROR_RESPONSE_PREVIEW = 200


class HyprlandUnavailableError(RuntimeError):
    """Hyprland is not running (no socket, or it does not accept connections)."""


class HyprlandRequestError(RuntimeError):
    """Hyprland answered a request with something other than expected."""


def control_socket_path(environment: Mapping[str, str] | None = None) -> Path:
    """Path of the current Hyprland instance's control socket.

    Raises:
        HyprlandUnavailableError: XDG_RUNTIME_DIR or
            HYPRLAND_INSTANCE_SIGNATURE is missing (not running inside Hyprland).
    """
    environment = os.environ if environment is None else environment
    runtime_directory = environment.get("XDG_RUNTIME_DIR")
    signature = environment.get("HYPRLAND_INSTANCE_SIGNATURE")
    if not runtime_directory or not signature:
        missing = [name for name, value in (("XDG_RUNTIME_DIR", runtime_directory),
                                            ("HYPRLAND_INSTANCE_SIGNATURE", signature)) if not value]
        raise HyprlandUnavailableError(
            f"hyprland_client:control_socket_path failed: missing variables {', '.join(missing)}; "
            "the service must be started from Hyprland (workspace-swipe.lua)")
    return Path(runtime_directory) / "hypr" / signature / ".socket.sock"


def build_pinch_call(phase: str, dx: float, dy: float, time_ms: int, cancelled: bool) -> str:
    """Builds the Lua function Hyprland runs for a pinch phase.

    It carries only validated numbers and a phase from a fixed list, so code
    cannot be injected into the dispatch.

    Raises:
        ValueError: Unknown phase or non-finite numbers.
    """
    if phase not in PHASES:
        raise ValueError(f"hyprland_client:build_pinch_call failed: unknown phase {phase!r}; expected one of {PHASES}")
    if not (math.isfinite(dx) and math.isfinite(dy)):
        raise ValueError(f"hyprland_client:build_pinch_call failed: non-finite delta (dx={dx!r}, dy={dy!r})")
    lua_cancelled = "true" if cancelled else "false"
    return (f"function() {LUA_PINCH_FUNCTION}('{phase}', {dx:.4f}, {dy:.4f}, {int(time_ms)}, {lua_cancelled}) end")


class HyprlandClient:
    """Control socket client: one connection per request, like hyprctl."""

    def __init__(self, socket_path: Path, timeout_seconds: float = HYPRLAND_SOCKET_TIMEOUT_SECONDS) -> None:
        self._socket_path = socket_path
        self._timeout_seconds = timeout_seconds

    @property
    def socket_path(self) -> Path:
        return self._socket_path

    def is_alive(self) -> bool:
        """Whether Hyprland's socket still exists."""
        return self._socket_path.exists()

    def request(self, command: str) -> bytes:
        """Sends a command (for example "dispatch ...") and returns the response.

        Raises:
            HyprlandUnavailableError: The socket does not exist or refuses the connection.
            HyprlandRequestError: I/O error or timeout during the request.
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
                f"HyprlandClient:request failed: could not connect to {self._socket_path} ({error.strerror})") from error
        except OSError as error:
            command_name = command.split(" ", 1)[0]
            raise HyprlandRequestError(
                f"HyprlandClient:request failed: command {command_name} on {self._socket_path}: {error}") from error

    def dispatch(self, expression: str) -> None:
        """Runs a dispatch and requires an "ok" response.

        Raises:
            HyprlandUnavailableError, HyprlandRequestError: See request.
        """
        response = self.request(f"dispatch {expression}")
        if response.strip() != HYPRLAND_OK_RESPONSE:
            preview = response[:ERROR_RESPONSE_PREVIEW].decode("utf-8", "replace")
            raise HyprlandRequestError(f"HyprlandClient:dispatch failed: Hyprland responded {preview!r}")

    def send_pinch_phase(self, phase: str, dx: float, dy: float, time_ms: int, cancelled: bool) -> None:
        """Sends a pinch phase to workspace-swipe.lua."""
        self.dispatch(build_pinch_call(phase, dx, dy, time_ms, cancelled))

    def get_float_option(self, name: str) -> float:
        """Numeric value of a Hyprland option (like hyprctl getoption).

        Raises:
            HyprlandRequestError: The option does not exist or is not numeric.
        """
        response = self.request(f"j/getoption {name}")
        try:
            option = json.loads(response)
            return float(option["float"] if "float" in option else option["int"])
        except (ValueError, KeyError, TypeError) as error:
            preview = response[:ERROR_RESPONSE_PREVIEW].decode("utf-8", "replace")
            raise HyprlandRequestError(
                f"HyprlandClient:get_float_option failed: option {name}, response {preview!r}") from error
