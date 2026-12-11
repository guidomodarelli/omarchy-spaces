"""Tests for the whole service: pinch source -> forwarding -> Hyprland socket."""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

from support import SERVICE_DIRECTORY, FakeHyprlandSocket
from gesture_forwarding import GESTURE_BEGIN, GESTURE_END, GESTURE_UPDATE, PinchEvent
from hyprland_client import HyprlandClient, HyprlandUnavailableError
from workspace_swipe_pinch import PinchSwipeService, log_file_path

SCRIPT = SERVICE_DIRECTORY / "workspace_swipe_pinch.py"


class ScriptedPinchSource:
    """Pinch source that delivers prepared batches (the service's own boundary)."""

    def __init__(self, batches: list[list[PinchEvent]]) -> None:
        self._batches = list(batches)
        # Real pipes so run() has something to wait on with selectors.
        self._libinput_read, self.libinput_write = os.pipe()
        self._udev_read, self.udev_write = os.pipe()
        self.udev_events = 0

    @property
    def libinput_fd(self) -> int:
        return self._libinput_read

    @property
    def udev_fd(self) -> int:
        return self._udev_read

    def read_pinch_events(self) -> list[PinchEvent]:
        os.read(self._libinput_read, 4096) if self._readable(self._libinput_read) else None
        return self._batches.pop(0) if self._batches else []

    def handle_udev_event(self) -> None:
        os.read(self._udev_read, 4096)
        self.udev_events += 1

    @staticmethod
    def _readable(descriptor: int) -> bool:
        import select
        return bool(select.select([descriptor], [], [], 0)[0])

    def close(self) -> None:
        for descriptor in (self._libinput_read, self.libinput_write, self._udev_read, self.udev_write):
            os.close(descriptor)


class PinchSwipeServiceTests(unittest.TestCase):
    def setUp(self) -> None:
        self.responses: dict[str, bytes] = {}
        self.fake = FakeHyprlandSocket(
            lambda request: next((response for key, response in self.responses.items() if key in request.decode()), b"ok"))
        self.client = HyprlandClient(self.fake.path)

    def tearDown(self) -> None:
        self.fake.close()

    def test_a_batch_is_sent_in_order_with_updates_merged(self) -> None:
        source = ScriptedPinchSource([[
            PinchEvent(GESTURE_BEGIN, 3, time_ms=1),
            PinchEvent(GESTURE_UPDATE, 3, dx=10, dy=1, time_ms=2),
            PinchEvent(GESTURE_UPDATE, 3, dx=20, dy=2, time_ms=3),
            PinchEvent(GESTURE_UPDATE, 3, dx=30, dy=3, time_ms=4),
            PinchEvent(GESTURE_END, 3, time_ms=5),
        ]])
        sent = PinchSwipeService(source, self.client).forward_pending_gestures()
        self.assertEqual(sent, 3)
        self.assertEqual(self.fake.dispatches(), [
            "function() omarchy_spaces_slide_pinch('start', 10.0000, 1.0000, 2, false) end",
            "function() omarchy_spaces_slide_pinch('update', 50.0000, 5.0000, 4, false) end",
            "function() omarchy_spaces_slide_pinch('finish', 0.0000, 0.0000, 5, false) end",
        ])

    def test_gesture_split_across_batches_keeps_its_state(self) -> None:
        source = ScriptedPinchSource([
            [PinchEvent(GESTURE_BEGIN, 3), PinchEvent(GESTURE_UPDATE, 3, dx=5, time_ms=1)],
            [PinchEvent(GESTURE_UPDATE, 3, dx=6, time_ms=2)],
            [PinchEvent(GESTURE_END, 3, time_ms=3)],
        ])
        service = PinchSwipeService(source, self.client)
        for _ in range(3):
            service.forward_pending_gestures()
        self.assertEqual([call.split("('")[1].split("'")[0] for call in self.fake.dispatches()],
                         ["start", "update", "finish"])

    def test_a_lua_error_is_logged_and_the_rest_still_goes(self) -> None:
        self.responses["'start'"] = "error: something failed in Lua".encode()
        source = ScriptedPinchSource([[PinchEvent(GESTURE_BEGIN, 3), PinchEvent(GESTURE_UPDATE, 3, dx=5),
                                       PinchEvent(GESTURE_END, 3)]])
        with self.assertLogs("workspace_swipe_pinch", level="ERROR") as logs:
            sent = PinchSwipeService(source, self.client).forward_pending_gestures()
        self.assertEqual(sent, 1)
        self.assertIn("phase start", logs.output[0])
        self.assertIn("something failed in Lua", logs.output[0])

    def test_hyprland_gone_propagates(self) -> None:
        self.fake.close()
        source = ScriptedPinchSource([[PinchEvent(GESTURE_BEGIN, 3), PinchEvent(GESTURE_UPDATE, 3, dx=5)]])
        with self.assertRaises(HyprlandUnavailableError):
            PinchSwipeService(source, self.client).forward_pending_gestures()

    def test_run_forwards_on_activity_and_ends_when_hyprland_disappears(self) -> None:
        source = ScriptedPinchSource([[PinchEvent(GESTURE_BEGIN, 3), PinchEvent(GESTURE_UPDATE, 3, dx=7),
                                       PinchEvent(GESTURE_END, 3)]])
        service = PinchSwipeService(source, self.client, alive_check_seconds=0.2)
        os.write(source.libinput_write, b"x")
        os.write(source.udev_write, b"x")
        import threading
        result: list[int] = []
        runner = threading.Thread(target=lambda: result.append(service.run()))
        runner.start()
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline and len(self.fake.dispatches()) < 2:
            time.sleep(0.02)
        self.assertEqual([call.split("('")[1].split("'")[0] for call in self.fake.dispatches()], ["start", "finish"])
        self.fake.close()
        runner.join(timeout=5)
        service.close()
        source.close()
        self.assertFalse(runner.is_alive(), "run() must end when the Hyprland socket disappears")
        self.assertEqual(result, [0])
        self.assertEqual(source.udev_events, 1)

    def test_stop_ends_run_immediately(self) -> None:
        source = ScriptedPinchSource([])
        # Deliberately long wait: stop() must wake the select, not wait for the check.
        service = PinchSwipeService(source, self.client, alive_check_seconds=60)
        import threading
        runner = threading.Thread(target=service.run)
        runner.start()
        time.sleep(0.2)
        stopped = time.monotonic()
        service.stop()
        runner.join(timeout=5)
        elapsed = time.monotonic() - stopped
        service.close()
        source.close()
        self.assertFalse(runner.is_alive(), "stop() must break the loop")
        self.assertLess(elapsed, 0.5, f"stop() took {elapsed:.2f} s")

    def test_two_finger_pinches_never_reach_hyprland(self) -> None:
        source = ScriptedPinchSource([[PinchEvent(GESTURE_BEGIN, 2), PinchEvent(GESTURE_UPDATE, 2, dx=50),
                                       PinchEvent(GESTURE_END, 2)]])
        self.assertEqual(PinchSwipeService(source, self.client).forward_pending_gestures(), 0)
        self.assertEqual(self.fake.requests, [])


class LogFilePathTests(unittest.TestCase):
    def test_uses_xdg_state_home(self) -> None:
        self.assertEqual(log_file_path({"XDG_STATE_HOME": "/tmp/state"}),
                         Path("/tmp/state/omarchy-spaces/workspace-swipe-pinch.log"))


class ScriptProcessTests(unittest.TestCase):
    """The real script, as workspace-swipe.lua starts it (python3 -I)."""

    def run_script(self, environment: dict[str, str], timeout: float = 20) -> subprocess.CompletedProcess:
        return subprocess.run([sys.executable, "-I", str(SCRIPT)], env=environment, capture_output=True,
                              text=True, timeout=timeout)

    def test_outside_hyprland_fails_with_a_clear_message(self) -> None:
        with tempfile.TemporaryDirectory() as state:
            environment = {"PATH": os.environ.get("PATH", ""), "XDG_STATE_HOME": state}
            result = self.run_script(environment)
            self.assertEqual(result.returncode, 1)
            self.assertIn("HYPRLAND_INSTANCE_SIGNATURE", result.stderr)
            log = Path(state, "omarchy-spaces", "workspace-swipe-pinch.log").read_text(encoding="utf-8")
            self.assertIn("HYPRLAND_INSTANCE_SIGNATURE", log)

    def test_starts_reads_sensitivity_and_stops_on_sigterm(self) -> None:
        """With a fake Hyprland: starts, reads the sensitivity and exits cleanly on SIGTERM."""
        fake = FakeHyprlandSocket(lambda request: b'{"option": "input:sensitivity", "float": 0.0, "set": true }'
                                  if request.startswith(b"j/getoption") else b"ok")
        runtime = Path(fake.path).parent
        signature_directory = runtime / "hypr" / "signature"
        signature_directory.mkdir(parents=True)
        (signature_directory / ".socket.sock").symlink_to(fake.path)
        with tempfile.TemporaryDirectory() as state:
            environment = {"PATH": os.environ.get("PATH", ""), "XDG_STATE_HOME": state,
                           "XDG_RUNTIME_DIR": str(runtime), "HYPRLAND_INSTANCE_SIGNATURE": "signature"}
            process = subprocess.Popen([sys.executable, "-I", str(SCRIPT)], env=environment,
                                       stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            try:
                log = Path(state, "omarchy-spaces", "workspace-swipe-pinch.log")
                deadline = time.monotonic() + 10
                while time.monotonic() < deadline and not (log.exists() and "Listening" in log.read_text()):
                    if process.poll() is not None:
                        break
                    time.sleep(0.1)
                if process.poll() is not None:
                    # Without permission on the touchpad it exits with 2 and a clear message: also valid.
                    self.assertEqual(process.returncode, 2, process.stderr.read())
                    self.assertIn("udev rule", log.read_text())
                    self.skipTest("no permission on the touchpad: the error was verified, not the signal shutdown")
                self.assertIn(b"j/getoption input:sensitivity", fake.requests)
                self.assertIsNone(process.poll(), "the service must keep running until the signal")
                signal_sent = time.monotonic()
                process.send_signal(15)
                self.assertEqual(process.wait(timeout=10), 0)
                self.assertLess(time.monotonic() - signal_sent, 1.0, "SIGTERM must shut the service down immediately")
                self.assertIn("Shutdown signal received", log.read_text(encoding="utf-8"))
            finally:
                if process.poll() is None:
                    process.kill()
                    process.wait()
                process.stdout.close()
                process.stderr.close()
                fake.close()


if __name__ == "__main__":
    unittest.main()
