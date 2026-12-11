#!/usr/bin/env python3
"""Rescata los swipes de tres dedos que libinput toma como pellizco (pinch).

libinput decide entre swipe y pinch con solo dos de los tres dedos (el de más
arriba y el de más abajo): si al arrancar se mueven en direcciones algo
distintas, emite un pinch. Al deslizar la mano los dedos se juntan un poco y
pasa seguido. Hyprland no hace nada con un pinch de tres dedos y el cambio de
escritorio se pierde.

Este servicio lee los touchpads con su propio contexto de libinput (que
clasifica igual que el de Hyprland) y manda cada pinch de tres dedos a
workspace-swipe.lua, que lo desliza como un swipe si fue horizontal y, si
Hyprland ya lo estaba siguiendo como swipe, lo descarta.

Lo arranca workspace-swipe.lua con flock; corre mientras Hyprland viva. Log en
$XDG_STATE_HOME/omarchy-spaces/workspace-swipe-pinch.log.

Uso: workspace_swipe_pinch.py [--debug]
"""

from __future__ import annotations

import argparse
import logging
import os
import selectors
import signal
import sys
from pathlib import Path

# Corre con python3 -I (sin el directorio del script en sys.path): los módulos
# hermanos se agregan a mano.
sys.path.insert(0, str(Path(__file__).resolve().parent))

from constants import (  # noqa: E402
    HYPRLAND_ALIVE_CHECK_SECONDS,
    HYPRLAND_SENSITIVITY_OPTION,
    LOG_DIRECTORY_NAME,
    LOG_FILE_NAME,
)
from gesture_forwarding import PinchSwipeForwarder, coalesce_updates  # noqa: E402
from hyprland_client import (  # noqa: E402
    HyprlandClient,
    HyprlandRequestError,
    HyprlandUnavailableError,
    control_socket_path,
)
from libinput_backend import LibinputUnavailableError, TouchpadPinchSource  # noqa: E402

LOGGER = logging.getLogger("workspace_swipe_pinch")

EXIT_OK = 0
EXIT_SETUP_FAILED = 1
EXIT_NO_TOUCHPAD = 2


def log_file_path(environment=os.environ) -> Path:
    state_home = environment.get("XDG_STATE_HOME") or str(Path.home() / ".local" / "state")
    return Path(state_home) / LOG_DIRECTORY_NAME / LOG_FILE_NAME


def configure_logging(debug: bool) -> Path:
    """Log en archivo (se pisa en cada arranque) y en stderr."""
    path = log_file_path()
    path.parent.mkdir(parents=True, exist_ok=True)
    handlers: list[logging.Handler] = [logging.FileHandler(path, mode="w", encoding="utf-8"),
                                       logging.StreamHandler(sys.stderr)]
    logging.basicConfig(level=logging.DEBUG if debug else logging.INFO, handlers=handlers,
                        format="%(asctime)s %(levelname)s %(message)s")
    return path


class PinchSwipeService:
    """Une la fuente de libinput, el reenvío y el cliente de Hyprland."""

    def __init__(self, source: TouchpadPinchSource, client: HyprlandClient,
                 forwarder: PinchSwipeForwarder | None = None,
                 alive_check_seconds: float = HYPRLAND_ALIVE_CHECK_SECONDS) -> None:
        self._source = source
        self._client = client
        self._forwarder = forwarder or PinchSwipeForwarder()
        self._alive_check_seconds = alive_check_seconds
        self._running = True
        # stop() escribe acá para despertar el select: Python lo reintenta
        # después de una señal (PEP 475) y si no, el servicio recién se
        # enteraría con el próximo evento del touchpad.
        self._wake_read, self._wake_write = os.pipe()
        os.set_blocking(self._wake_write, False)

    def stop(self) -> None:
        """Pide terminar run(); se puede llamar desde un manejador de señal."""
        self._running = False
        try:
            os.write(self._wake_write, b"x")
        except (BlockingIOError, OSError):
            pass  # El pipe lleno ya despierta el select; cerrado, ya terminó.

    def close(self) -> None:
        for descriptor in (self._wake_read, self._wake_write):
            try:
                os.close(descriptor)
            except OSError:
                pass

    def forward_pending_gestures(self) -> int:
        """Lee los pinch pendientes y los manda a Hyprland. Devuelve cuántas fases mandó.

        Raises:
            HyprlandUnavailableError: Hyprland se cerró.
        """
        phases = []
        for event in self._source.read_pinch_events():
            phases.extend(self._forwarder.handle(event))
        sent = 0
        for phase in coalesce_updates(phases):
            try:
                self._client.send_pinch_phase(phase.phase, phase.dx, phase.dy, phase.time_ms, phase.cancelled)
                sent += 1
                LOGGER.debug("Pinch %s dx=%.2f dy=%.2f t=%d cancelado=%s",
                             phase.phase, phase.dx, phase.dy, phase.time_ms, phase.cancelled)
            except HyprlandRequestError as error:
                LOGGER.error("PinchSwipeService:forward_pending_gestures failed: fase %s: %s", phase.phase, error)
        return sent

    def run(self) -> int:
        """Atiende touchpads y udev hasta que Hyprland se cierre o llegue una señal."""
        with selectors.DefaultSelector() as selector:
            selector.register(self._source.libinput_fd, selectors.EVENT_READ, "libinput")
            selector.register(self._source.udev_fd, selectors.EVENT_READ, "udev")
            selector.register(self._wake_read, selectors.EVENT_READ, "wake")
            while self._running:
                ready = selector.select(timeout=self._alive_check_seconds)
                if not ready and not self._client.is_alive():
                    LOGGER.info("Hyprland ya no corre (%s no existe): el servicio termina", self._client.socket_path)
                    return EXIT_OK
                for key, _events in ready:
                    if key.data == "wake":
                        LOGGER.info("Señal de cierre recibida: el servicio termina")
                        return EXIT_OK
                    if key.data == "udev":
                        self._source.handle_udev_event()
                    else:
                        try:
                            self.forward_pending_gestures()
                        except HyprlandUnavailableError as error:
                            LOGGER.info("Hyprland ya no corre: el servicio termina (%s)", error)
                            return EXIT_OK
        return EXIT_OK


def read_accel_speed(client: HyprlandClient) -> float:
    """La sensibilidad de Hyprland, para que los deltas midan como los del swipe."""
    try:
        return client.get_float_option(HYPRLAND_SENSITIVITY_OPTION)
    except (HyprlandRequestError, HyprlandUnavailableError) as error:
        LOGGER.warning("No se pudo leer %s de Hyprland; se usa 0: %s", HYPRLAND_SENSITIVITY_OPTION, error)
        return 0.0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Rescata los swipes de tres dedos que libinput toma como pinch.")
    parser.add_argument("--debug", action="store_true", help="registra cada fase mandada a Hyprland")
    arguments = parser.parse_args(argv)
    log_path = configure_logging(arguments.debug)

    try:
        client = HyprlandClient(control_socket_path())
    except HyprlandUnavailableError as error:
        LOGGER.error("%s", error)
        return EXIT_SETUP_FAILED

    try:
        source = TouchpadPinchSource(accel_speed=read_accel_speed(client))
    except LibinputUnavailableError as error:
        LOGGER.error("%s", error)
        return EXIT_SETUP_FAILED

    service = PinchSwipeService(source, client)
    for signal_number in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(signal_number, lambda *_: service.stop())
    try:
        touchpads = source.scan_touchpads()
        if not touchpads and source.open_failures:
            LOGGER.error(
                "workspace_swipe_pinch:main failed: hay touchpads pero no se pudo abrir ninguno (%s). Revisar la "
                "regla udev del paso omarchy_workspace_swipe_pinch de setup.sh. Log: %s",
                ", ".join(source.open_failures), log_path)
            return EXIT_NO_TOUCHPAD
        # Sin touchpads conectados, espera a que se conecte uno (aviso de udev).
        LOGGER.info("Escuchando pinch de tres dedos en %s; Hyprland en %s",
                    ", ".join(touchpads) or "ningún touchpad todavía", client.socket_path)
        return service.run()
    finally:
        service.close()
        source.close()


if __name__ == "__main__":
    sys.exit(main())
