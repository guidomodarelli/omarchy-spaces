"""Tests for the Hyprland client against a real Unix socket (and against the
real Hyprland if the test runs inside a session)."""

from __future__ import annotations

import math
import os
import time
import unittest
from pathlib import Path

from support import FakeHyprlandSocket
from hyprland_client import (
    HyprlandClient,
    HyprlandRequestError,
    HyprlandUnavailableError,
    build_pinch_call,
    control_socket_path,
)


class BuildPinchCallTests(unittest.TestCase):
    def test_formats_a_lua_function(self) -> None:
        self.assertEqual(build_pinch_call("update", 12.345678, -3.5, 1234, False),
                         "function() omarchy_spaces_slide_pinch('update', 12.3457, -3.5000, 1234, false) end")
        self.assertTrue(build_pinch_call("finish", 0, 0, 9, True).endswith("0.0000, 0.0000, 9, true) end"))

    def test_rejects_unknown_phases(self) -> None:
        for phase in ("bogus", "start'); os.exit() --", ""):
            with self.subTest(phase=phase), self.assertRaises(ValueError):
                build_pinch_call(phase, 1, 1, 1, False)

    def test_rejects_non_finite_numbers(self) -> None:
        for dx, dy in ((math.nan, 0), (0, math.inf), (-math.inf, 1)):
            with self.subTest(dx=dx, dy=dy), self.assertRaises(ValueError):
                build_pinch_call("update", dx, dy, 1, False)


class ControlSocketPathTests(unittest.TestCase):
    def test_builds_the_hyprland_path(self) -> None:
        path = control_socket_path({"XDG_RUNTIME_DIR": "/run/user/1000", "HYPRLAND_INSTANCE_SIGNATURE": "abc_1"})
        self.assertEqual(path, Path("/run/user/1000/hypr/abc_1/.socket.sock"))

    def test_missing_variables_are_named(self) -> None:
        with self.assertRaisesRegex(HyprlandUnavailableError, "HYPRLAND_INSTANCE_SIGNATURE"):
            control_socket_path({"XDG_RUNTIME_DIR": "/run/user/1000"})


class HyprlandClientTests(unittest.TestCase):
    def setUp(self) -> None:
        self.responses: dict[bytes, bytes] = {}
        self.fake = FakeHyprlandSocket(lambda request: self.responses.get(request, b"ok"))
        self.client = HyprlandClient(self.fake.path)

    def tearDown(self) -> None:
        self.fake.close()

    def test_send_pinch_phase_dispatches_the_lua_call(self) -> None:
        self.client.send_pinch_phase("start", 40, 5, 9000, False)
        self.assertEqual(self.fake.dispatches(),
                         ["function() omarchy_spaces_slide_pinch('start', 40.0000, 5.0000, 9000, false) end"])

    def test_lua_error_response_raises_with_the_message(self) -> None:
        expression = "function() fails() end"
        self.responses[f"dispatch {expression}".encode()] = b"error: attempt to call a nil value (global 'fails')"
        with self.assertRaisesRegex(HyprlandRequestError, "attempt to call a nil value"):
            self.client.dispatch(expression)

    def test_get_float_option_reads_float_and_int(self) -> None:
        self.responses[b"j/getoption input:sensitivity"] = b'{"option": "input:sensitivity", "float": -0.25, "set": true }'
        self.responses[b"j/getoption gestures:workspace_swipe_distance"] = b'{"option": "x", "int": 300, "set": false }'
        self.assertEqual(self.client.get_float_option("input:sensitivity"), -0.25)
        self.assertEqual(self.client.get_float_option("gestures:workspace_swipe_distance"), 300.0)

    def test_get_float_option_unknown_option(self) -> None:
        self.responses[b"j/getoption no:exists"] = b"no such option"
        with self.assertRaisesRegex(HyprlandRequestError, "no:exists"):
            self.client.get_float_option("no:exists")

    def test_missing_socket_is_unavailable(self) -> None:
        client = HyprlandClient(self.fake.path.with_name("does-not-exist.sock"))
        self.assertFalse(client.is_alive())
        with self.assertRaises(HyprlandUnavailableError):
            client.dispatch("function() end")

    def test_closed_server_is_unavailable(self) -> None:
        self.fake.close()
        with self.assertRaises(HyprlandUnavailableError):
            self.client.dispatch("function() end")

    def test_many_quick_requests_arrive_in_order(self) -> None:
        for index in range(200):
            self.client.send_pinch_phase("update", index, 0, index, False)
        sent = [call.split("'update', ")[1].split(".", 1)[0] for call in self.fake.dispatches()]
        self.assertEqual(sent, [str(index) for index in range(200)])


@unittest.skipUnless(os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"), "outside a Hyprland session")
class RealHyprlandTests(unittest.TestCase):
    """Against the real Hyprland: requests with no visible effect."""

    def setUp(self) -> None:
        self.client = HyprlandClient(control_socket_path())

    def test_noop_dispatch_returns_ok(self) -> None:
        self.client.dispatch("function() end")

    def test_lua_error_is_reported(self) -> None:
        with self.assertRaisesRegex(HyprlandRequestError, "nil value"):
            self.client.dispatch("function() nonexistent_test_function() end")

    def test_reads_the_sensitivity(self) -> None:
        sensitivity = self.client.get_float_option("input:sensitivity")
        self.assertTrue(-1.0 <= sensitivity <= 1.0)

    def test_dispatch_latency_is_small(self) -> None:
        started = time.monotonic()
        for _ in range(50):
            self.client.dispatch("function() end")
        average_ms = (time.monotonic() - started) / 50 * 1000
        self.assertLess(average_ms, 5.0, f"each dispatch takes {average_ms:.2f} ms")


if __name__ == "__main__":
    unittest.main()
