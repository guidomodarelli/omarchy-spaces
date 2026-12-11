"""Tests for the backend using the system's real libinput and udev."""

from __future__ import annotations

import errno
import os
import unittest

import support  # noqa: F401
from libinput_backend import TouchpadPinchSource


def connected_touchpads() -> list[str]:
    """Touchpads according to udev, read from /run/udev (without libudev)."""
    nodes = []
    for name in sorted(os.listdir("/dev/input")):
        if not name.startswith("event"):
            continue
        try:
            with open(f"/sys/class/input/{name}/device/uevent", encoding="utf-8"):
                pass
            major_minor = os.stat(f"/dev/input/{name}").st_rdev
            data = f"/run/udev/data/c{os.major(major_minor)}:{os.minor(major_minor)}"
            with open(data, encoding="utf-8") as handle:
                if "E:ID_INPUT_TOUCHPAD=1" in handle.read():
                    nodes.append(f"/dev/input/{name}")
        except OSError:
            continue
    return nodes


TOUCHPADS = connected_touchpads()


class TouchpadPinchSourceTests(unittest.TestCase):
    def test_creates_and_closes_contexts(self) -> None:
        source = TouchpadPinchSource(open_device=lambda *_: (_ for _ in ()).throw(PermissionError(errno.EACCES, "denied")))
        try:
            self.assertGreaterEqual(source.libinput_fd, 0)
            self.assertGreaterEqual(source.udev_fd, 0)
            self.assertEqual(source.read_pinch_events(), [])
        finally:
            source.close()
        source.close()  # Closing twice does not fail.

    def test_missing_node_is_not_added(self) -> None:
        source = TouchpadPinchSource()
        try:
            with self.assertLogs("libinput_backend", level="ERROR") as logs:
                self.assertFalse(source.add_device("/dev/input/event-does-not-exist"))
            self.assertIn("event-does-not-exist", logs.output[0])
            self.assertEqual(source.device_nodes, [])
        finally:
            source.close()

    @unittest.skipUnless(TOUCHPADS, "no touchpads connected")
    def test_permission_denied_is_reported_with_the_fix(self) -> None:
        def deny(path: str, _flags: int) -> int:
            raise PermissionError(errno.EACCES, "Permission denied", path)

        source = TouchpadPinchSource(open_device=deny)
        try:
            with self.assertLogs("libinput_backend", level="ERROR") as logs:
                self.assertEqual(source.scan_touchpads(), [])
            self.assertEqual(set(source.open_failures), set(TOUCHPADS))
            self.assertTrue(all(code == errno.EACCES for code in source.open_failures.values()))
            self.assertIn("omarchy_workspace_swipe_pinch", logs.output[0])
        finally:
            source.close()

    @unittest.skipUnless(TOUCHPADS, "no touchpads connected")
    def test_unexpected_open_error_returns_an_error_not_stdin(self) -> None:
        def explode(_path: str, _flags: int) -> int:
            raise RuntimeError("unexpected failure")

        source = TouchpadPinchSource(open_device=explode)
        try:
            with self.assertLogs("libinput_backend", level="ERROR"):
                self.assertEqual(source.scan_touchpads(), [])
            self.assertTrue(all(code == errno.EIO for code in source.open_failures.values()))
        finally:
            source.close()

    @unittest.skipUnless(TOUCHPADS and all(os.access(node, os.R_OK) for node in TOUCHPADS),
                         "no read permission on the touchpads (udev rule missing)")
    def test_opens_the_real_touchpads(self) -> None:
        source = TouchpadPinchSource()
        try:
            self.assertEqual(sorted(source.scan_touchpads()), TOUCHPADS)
            self.assertEqual(source.device_nodes, TOUCHPADS)
            self.assertEqual(source.open_failures, {})
            # With no touchpad input there is no pinch (other events may appear; they are discarded).
            self.assertEqual([event for event in source.read_pinch_events() if event.stage != "begin"], [])
            source.remove_device(TOUCHPADS[0])
            self.assertNotIn(TOUCHPADS[0], source.device_nodes)
            self.assertTrue(source.add_device(TOUCHPADS[0]))
        finally:
            source.close()


if __name__ == "__main__":
    unittest.main()
