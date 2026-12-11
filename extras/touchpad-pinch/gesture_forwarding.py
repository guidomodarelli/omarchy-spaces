"""Decides which libinput gestures go to workspace-swipe.lua, and with which phase.

It touches neither libinput nor Hyprland: it receives already-read events and
returns the phases to forward, so it can be tested without a touchpad.
"""

from __future__ import annotations

from dataclasses import dataclass, replace
from typing import Iterable

from constants import PHASE_FINISH, PHASE_START, PHASE_UPDATE, PINCH_SCALE_LIMIT, SWIPE_FINGER_COUNT

GESTURE_BEGIN = "begin"
GESTURE_UPDATE = "update"
GESTURE_END = "end"


@dataclass(frozen=True)
class PinchEvent:
    """A libinput pinch event.

    Attributes:
        stage: GESTURE_BEGIN, GESTURE_UPDATE or GESTURE_END.
        finger_count: Fingers in the gesture.
        dx: Horizontal movement of the fingers' center (accelerated, like the
            swipe delta Hyprland receives).
        dy: Vertical movement of the fingers' center.
        time_ms: libinput event time, in milliseconds.
        cancelled: On GESTURE_END, whether libinput cancelled the gesture.
        scale: Distance between the fingers relative to the start (1 = no change).
    """

    stage: str
    finger_count: int
    dx: float = 0.0
    dy: float = 0.0
    time_ms: int = 0
    cancelled: bool = False
    scale: float = 1.0


@dataclass(frozen=True)
class ForwardedPhase:
    """A phase for LUA_PINCH_FUNCTION in workspace-swipe.lua."""

    phase: str
    dx: float
    dy: float
    time_ms: int
    cancelled: bool = False


class PinchSwipeForwarder:
    """Converts three-finger pinches into start, update and finish phases.

    The start is emitted with the first movement (not with libinput's begin,
    which carries no delta) and the finish only if a start was emitted. Pinches
    with any other finger count are ignored entirely. If the scale strays from
    1 by more than scale_limit, it is a real pinch: it is cancelled and the
    rest is ignored.
    """

    def __init__(self, finger_count: int = SWIPE_FINGER_COUNT, scale_limit: float = PINCH_SCALE_LIMIT) -> None:
        self._finger_count = finger_count
        self._scale_limit = scale_limit
        self._tracking = False
        self._started = False

    @property
    def tracking(self) -> bool:
        """Whether a three-finger pinch is in progress."""
        return self._tracking

    def handle(self, event: PinchEvent) -> list[ForwardedPhase]:
        """Processes an event and returns the phases to forward (possibly none)."""
        if event.stage == GESTURE_BEGIN:
            phases = self._abandon(event.time_ms)
            self._tracking = event.finger_count == self._finger_count
            self._started = False
            return phases
        if not self._tracking:
            return []
        if event.stage == GESTURE_UPDATE:
            if abs(event.scale - 1.0) > self._scale_limit:
                phases = self._abandon(event.time_ms)
                self._tracking = False
                self._started = False
                return phases
            phase = PHASE_UPDATE if self._started else PHASE_START
            self._started = True
            return [ForwardedPhase(phase, event.dx, event.dy, event.time_ms)]
        if event.stage == GESTURE_END:
            started = self._started
            self._tracking = False
            self._started = False
            if not started:
                return []
            return [ForwardedPhase(PHASE_FINISH, 0.0, 0.0, event.time_ms, event.cancelled)]
        return []

    def _abandon(self, time_ms: int) -> list[ForwardedPhase]:
        """Closes as cancelled a pinch left without an end (should not happen)."""
        if not (self._tracking and self._started):
            return []
        return [ForwardedPhase(PHASE_FINISH, 0.0, 0.0, time_ms, cancelled=True)]


def coalesce_updates(phases: Iterable[ForwardedPhase]) -> list[ForwardedPhase]:
    """Merges consecutive updates into one, summing the movement.

    If the service falls behind (several events waiting), Hyprland receives one
    request per batch instead of one per event, without losing travel. The time
    is that of the last update, so the velocity comes out right.
    """
    merged: list[ForwardedPhase] = []
    for phase in phases:
        previous = merged[-1] if merged else None
        if phase.phase == PHASE_UPDATE and previous is not None and previous.phase == PHASE_UPDATE:
            merged[-1] = replace(previous, dx=previous.dx + phase.dx, dy=previous.dy + phase.dy, time_ms=phase.time_ms)
        else:
            merged.append(phase)
    return merged
