"""Tests del reenvío de pinch. Correr con:
python3 -m unittest discover -v -s configs/omarchy/workspace-swipe-pinch/tests
"""

from __future__ import annotations

import unittest

import support  # noqa: F401  (agrega el directorio del servicio a sys.path)
from gesture_forwarding import (
    GESTURE_BEGIN,
    GESTURE_END,
    GESTURE_UPDATE,
    ForwardedPhase,
    PinchEvent,
    PinchSwipeForwarder,
    coalesce_updates,
)


def feed(forwarder: PinchSwipeForwarder, events: list[PinchEvent]) -> list[ForwardedPhase]:
    phases: list[ForwardedPhase] = []
    for event in events:
        phases.extend(forwarder.handle(event))
    return phases


class PinchSwipeForwarderTests(unittest.TestCase):
    def test_three_finger_pinch_becomes_start_update_finish(self) -> None:
        phases = feed(PinchSwipeForwarder(), [
            PinchEvent(GESTURE_BEGIN, 3, time_ms=100),
            PinchEvent(GESTURE_UPDATE, 3, dx=25.5, dy=4.1, time_ms=106),
            PinchEvent(GESTURE_UPDATE, 3, dx=38.7, dy=8.4, time_ms=113),
            PinchEvent(GESTURE_END, 3, time_ms=140),
        ])
        self.assertEqual([phase.phase for phase in phases], ["start", "update", "finish"])
        self.assertEqual((phases[0].dx, phases[0].dy, phases[0].time_ms), (25.5, 4.1, 106))
        self.assertEqual((phases[1].dx, phases[1].time_ms), (38.7, 113))
        self.assertEqual((phases[2].dx, phases[2].dy, phases[2].time_ms, phases[2].cancelled), (0.0, 0.0, 140, False))

    def test_other_finger_counts_are_ignored(self) -> None:
        for fingers in (2, 4):
            with self.subTest(fingers=fingers):
                phases = feed(PinchSwipeForwarder(), [
                    PinchEvent(GESTURE_BEGIN, fingers),
                    PinchEvent(GESTURE_UPDATE, fingers, dx=50),
                    PinchEvent(GESTURE_END, fingers),
                ])
                self.assertEqual(phases, [])

    def test_pinch_without_movement_sends_nothing(self) -> None:
        phases = feed(PinchSwipeForwarder(), [PinchEvent(GESTURE_BEGIN, 3), PinchEvent(GESTURE_END, 3)])
        self.assertEqual(phases, [])

    def test_cancelled_end_is_forwarded(self) -> None:
        phases = feed(PinchSwipeForwarder(), [
            PinchEvent(GESTURE_BEGIN, 3),
            PinchEvent(GESTURE_UPDATE, 3, dx=10),
            PinchEvent(GESTURE_END, 3, time_ms=50, cancelled=True),
        ])
        self.assertTrue(phases[-1].cancelled)

    def test_new_begin_without_end_cancels_the_previous(self) -> None:
        phases = feed(PinchSwipeForwarder(), [
            PinchEvent(GESTURE_BEGIN, 3),
            PinchEvent(GESTURE_UPDATE, 3, dx=10, time_ms=10),
            PinchEvent(GESTURE_BEGIN, 3, time_ms=20),
            PinchEvent(GESTURE_UPDATE, 3, dx=5, time_ms=30),
        ])
        self.assertEqual([(phase.phase, phase.cancelled) for phase in phases],
                         [("start", False), ("finish", True), ("start", False)])

    def test_measured_misclassified_swipes_pass_the_scale_limit(self) -> None:
        # Escalas extremas medidas en swipes reales que libinput tomó como pinch.
        for scale in (0.81, 0.83, 1.09):
            with self.subTest(scale=scale):
                phases = feed(PinchSwipeForwarder(), [
                    PinchEvent(GESTURE_BEGIN, 3),
                    PinchEvent(GESTURE_UPDATE, 3, dx=40, scale=scale),
                    PinchEvent(GESTURE_END, 3),
                ])
                self.assertEqual([phase.phase for phase in phases], ["start", "finish"])
                self.assertFalse(phases[-1].cancelled)

    def test_a_real_pinch_is_cancelled_and_the_rest_ignored(self) -> None:
        for closing_scale in (0.65, 1.4):
            with self.subTest(scale=closing_scale):
                phases = feed(PinchSwipeForwarder(), [
                    PinchEvent(GESTURE_BEGIN, 3),
                    PinchEvent(GESTURE_UPDATE, 3, dx=4, scale=0.95, time_ms=1),
                    PinchEvent(GESTURE_UPDATE, 3, dx=3, scale=closing_scale, time_ms=2),
                    PinchEvent(GESTURE_UPDATE, 3, dx=50, scale=closing_scale, time_ms=3),
                    PinchEvent(GESTURE_END, 3, time_ms=4),
                ])
                self.assertEqual([(phase.phase, phase.cancelled) for phase in phases],
                                 [("start", False), ("finish", True)])

    def test_a_real_pinch_from_the_first_update_sends_nothing(self) -> None:
        phases = feed(PinchSwipeForwarder(), [
            PinchEvent(GESTURE_BEGIN, 3),
            PinchEvent(GESTURE_UPDATE, 3, dx=2, scale=0.5),
            PinchEvent(GESTURE_END, 3),
        ])
        self.assertEqual(phases, [])

    def test_events_outside_a_pinch_are_ignored(self) -> None:
        forwarder = PinchSwipeForwarder()
        self.assertEqual(forwarder.handle(PinchEvent(GESTURE_UPDATE, 3, dx=10)), [])
        self.assertEqual(forwarder.handle(PinchEvent(GESTURE_END, 3)), [])
        self.assertFalse(forwarder.tracking)

    def test_two_finger_pinch_after_three_does_not_leak(self) -> None:
        forwarder = PinchSwipeForwarder()
        feed(forwarder, [PinchEvent(GESTURE_BEGIN, 3), PinchEvent(GESTURE_UPDATE, 3, dx=1), PinchEvent(GESTURE_END, 3)])
        phases = feed(forwarder, [PinchEvent(GESTURE_BEGIN, 2), PinchEvent(GESTURE_UPDATE, 2, dx=9), PinchEvent(GESTURE_END, 2)])
        self.assertEqual(phases, [])


class CoalesceUpdatesTests(unittest.TestCase):
    def test_consecutive_updates_are_summed_with_last_time(self) -> None:
        merged = coalesce_updates([
            ForwardedPhase("start", 1, 1, 10),
            ForwardedPhase("update", 2, 3, 20),
            ForwardedPhase("update", 4, -1, 30),
            ForwardedPhase("update", 1, 0, 40),
            ForwardedPhase("finish", 0, 0, 50),
        ])
        self.assertEqual(merged, [
            ForwardedPhase("start", 1, 1, 10),
            ForwardedPhase("update", 7, 2, 40),
            ForwardedPhase("finish", 0, 0, 50),
        ])

    def test_start_and_finish_are_never_merged(self) -> None:
        phases = [ForwardedPhase("start", 1, 0, 1), ForwardedPhase("finish", 0, 0, 2),
                  ForwardedPhase("start", 3, 0, 3), ForwardedPhase("update", 1, 0, 4)]
        self.assertEqual(coalesce_updates(phases), phases)

    def test_empty(self) -> None:
        self.assertEqual(coalesce_updates([]), [])


if __name__ == "__main__":
    unittest.main()
