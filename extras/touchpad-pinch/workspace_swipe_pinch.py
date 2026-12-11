#!/usr/bin/env python3
"""Rescues three-finger swipes that libinput reads as a pinch.

libinput decides between swipe and pinch using only two of the three fingers
(the topmost and the bottommost): if they start moving in slightly different
directions, it emits a pinch. When sliding the hand the fingers come a bit
closer together, so this happens often. Hyprland does nothing with a
three-finger pinch and the desktop switch is lost.

This service reads the touchpads with its own libinput context (which
classifies the same way Hyprland's does) and forwards each three-finger pinch
to workspace-swipe.lua, which slides it like a swipe if it was horizontal and,
if Hyprland was already tracking it as a swipe, discards it.

Started by workspace-swipe.lua with flock; runs while Hyprland is alive. Log in
$XDG_STATE_HOME/omarchy-spaces/workspace-swipe-pinch.log.

Usage: workspace_swipe_pinch.py [--debug]
"""

from __future__ import annotations

import argparse
import logging
import os
import selectors
import signal
import sys
from pathlib import Path

# Runs with python3 -I (without the script directory in sys.path): sibling
# modules are added by hand.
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
    """Logs to a file (overwritten on each start) and to stderr."""
    path = log_file_path()
    path.parent.mkdir(parents=True, exist_ok=True)
    handlers: list[logging.Handler] = [logging.FileHandler(path, mode="w", encoding="utf-8"),
                                       logging.StreamHandler(sys.stderr)]
    logging.basicConfig(level=logging.DEBUG if debug else logging.INFO, handlers=handlers,
                        format="%(asctime)s %(levelname)s %(message)s")
    return path


class PinchSwipeService:
    """Ties together the libinput source, the forwarding and the Hyprland client."""

    def __init__(self, source: TouchpadPinchSource, client: HyprlandClient,
                 forwarder: PinchSwipeForwarder | None = None,
                 alive_check_seconds: float = HYPRLAND_ALIVE_CHECK_SECONDS) -> None:
        self._source = source
        self._client = client
        self._forwarder = forwarder or PinchSwipeForwarder()
        self._alive_check_seconds = alive_check_seconds
        self._running = True
        # stop() writes here to wake the select: Python retries it after a
        # signal (PEP 475), and otherwise the service would only notice on the
        # next touchpad event.
        self._wake_read, self._wake_write = os.pipe()
        os.set_blocking(self._wake_write, False)

    def stop(self) -> None:
        """Asks run() to finish; can be called from a signal handler."""
        self._running = False
        try:
            os.write(self._wake_write, b"x")
        except (BlockingIOError, OSError):
            pass  # A full pipe already wakes the select; if closed, it has already finished.

    def close(self) -> None:
        for descriptor in (self._wake_read, self._wake_write):
            try:
                os.close(descriptor)
            except OSError:
                pass

    def forward_pending_gestures(self) -> int:
        """Reads pending pinches and forwards them to Hyprland. Returns how many phases were sent.

        Raises:
            HyprlandUnavailableError: Hyprland closed.
        """
        phases = []
        for event in self._source.read_pinch_events():
            phases.extend(self._forwarder.handle(event))
        sent = 0
        for phase in coalesce_updates(phases):
            try:
                self._client.send_pinch_phase(phase.phase, phase.dx, phase.dy, phase.time_ms, phase.cancelled)
                sent += 1
                LOGGER.debug("Pinch %s dx=%.2f dy=%.2f t=%d cancelled=%s",
                             phase.phase, phase.dx, phase.dy, phase.time_ms, phase.cancelled)
            except HyprlandRequestError as error:
                LOGGER.error("PinchSwipeService:forward_pending_gestures failed: phase %s: %s", phase.phase, error)
        return sent

    def run(self) -> int:
        """Serves touchpads and udev until Hyprland closes or a signal arrives."""
        with selectors.DefaultSelector() as selector:
            selector.register(self._source.libinput_fd, selectors.EVENT_READ, "libinput")
            selector.register(self._source.udev_fd, selectors.EVENT_READ, "udev")
            selector.register(self._wake_read, selectors.EVENT_READ, "wake")
            while self._running:
                ready = selector.select(timeout=self._alive_check_seconds)
                if not ready and not self._client.is_alive():
                    LOGGER.info("Hyprland is no longer running (%s does not exist): the service is exiting", self._client.socket_path)
                    return EXIT_OK
                for key, _events in ready:
                    if key.data == "wake":
                        LOGGER.info("Shutdown signal received: the service is exiting")
                        return EXIT_OK
                    if key.data == "udev":
                        self._source.handle_udev_event()
                    else:
                        try:
                            self.forward_pending_gestures()
                        except HyprlandUnavailableError as error:
                            LOGGER.info("Hyprland is no longer running: the service is exiting (%s)", error)
                            return EXIT_OK
        return EXIT_OK


def read_accel_speed(client: HyprlandClient) -> float:
    """Hyprland's sensitivity, so the deltas measure like the swipe's."""
    try:
        return client.get_float_option(HYPRLAND_SENSITIVITY_OPTION)
    except (HyprlandRequestError, HyprlandUnavailableError) as error:
        LOGGER.warning("Could not read %s from Hyprland; using 0: %s", HYPRLAND_SENSITIVITY_OPTION, error)
        return 0.0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Rescues three-finger swipes that libinput reads as a pinch.")
    parser.add_argument("--debug", action="store_true", help="log each phase sent to Hyprland")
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
                "workspace_swipe_pinch:main failed: touchpads exist but none could be opened (%s). Check the "
                "udev rule from the omarchy_workspace_swipe_pinch step of setup.sh. Log: %s",
                ", ".join(source.open_failures), log_path)
            return EXIT_NO_TOUCHPAD
        # With no touchpads connected, waits for one to connect (udev notification).
        LOGGER.info("Listening for three-finger pinches on %s; Hyprland at %s",
                    ", ".join(touchpads) or "no touchpad yet", client.socket_path)
        return service.run()
    finally:
        service.close()
        source.close()


if __name__ == "__main__":
    sys.exit(main())
