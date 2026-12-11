"""Tests for the libinput debug-events parser used by e2e_replay.py.

The lines are real, copied from libinput debug-events 1.32 (with tabs).
"""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from e2e_replay import parse_gesture_line  # noqa: E402


class ParseGestureLineTests(unittest.TestCase):
    def test_first_update_without_repeat_counter(self) -> None:
        parsed = parse_gesture_line(" event20  GESTURE_SWIPE_UPDATE         +5.774s\t3  3.92/-14.54 ( 3.73/-13.82 unaccelerated)")
        self.assertEqual((parsed.node, parsed.kind, parsed.stage, parsed.fingers), ("event20", "SWIPE", "UPDATE", 3))
        self.assertEqual((parsed.dx, parsed.dy), (3.92, -14.54))

    def test_repeated_update_with_counter_is_not_lost(self) -> None:
        # The counter ("2") before the time used to make the line get discarded.
        parsed = parse_gesture_line(" event20  GESTURE_SWIPE_UPDATE      2  +5.780s\t3  7.18/-23.83 ( 4.82/-16.01 unaccelerated)")
        self.assertIsNotNone(parsed)
        self.assertEqual((parsed.fingers, parsed.dx, parsed.dy), (3, 7.18, -23.83))

    def test_pinch_update_reads_the_scale(self) -> None:
        parsed = parse_gesture_line(" event4   GESTURE_PINCH_UPDATE      2  +2.876s\t3 23.88/-0.96 (16.45/-0.66 unaccelerated)  0.97 @ -0.63")
        self.assertEqual((parsed.kind, parsed.dx, parsed.scale), ("PINCH", 23.88, 0.97))

    def test_begin_and_end_including_cancelled(self) -> None:
        begin = parse_gesture_line(" event20  GESTURE_SWIPE_BEGIN          +5.767s\t3")
        end = parse_gesture_line(" event20  GESTURE_SWIPE_END            +9.036s\t3 cancelled")
        self.assertEqual((begin.stage, begin.fingers, begin.cancelled), ("BEGIN", 3, False))
        self.assertEqual((end.stage, end.cancelled), ("END", True))

    def test_device_added_line_has_a_leading_dash(self) -> None:
        parsed = parse_gesture_line("-event20  GESTURE_HOLD_BEGIN           +1.000s\t1")
        self.assertIsNone(parsed, "holds are neither swipe nor pinch gestures")

    def test_other_lines_are_ignored(self) -> None:
        for line in ("-event20  DEVICE_ADDED                 IMG4100:00 4D49:4150 Touchpad",
                     " event20  POINTER_MOTION               +1.000s\t  1.00/  0.00 ( 1.00/  0.00 unaccelerated)", ""):
            with self.subTest(line=line):
                self.assertIsNone(parse_gesture_line(line))


if __name__ == "__main__":
    unittest.main()
