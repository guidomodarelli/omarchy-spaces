"""Decide qué gestos de libinput se mandan a workspace-swipe.lua y con qué fase.

No toca libinput ni Hyprland: recibe eventos ya leídos y devuelve las fases a
mandar, así se prueba sin touchpad.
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
    """Un evento de pinch de libinput.

    Attributes:
        stage: GESTURE_BEGIN, GESTURE_UPDATE o GESTURE_END.
        finger_count: Dedos del gesto.
        dx: Movimiento horizontal del centro de los dedos (acelerado, como el
            delta de swipe que recibe Hyprland).
        dy: Movimiento vertical del centro de los dedos.
        time_ms: Tiempo del evento de libinput, en milisegundos.
        cancelled: En GESTURE_END, si libinput canceló el gesto.
        scale: Distancia entre los dedos relativa al inicio (1 = sin cambio).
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
    """Una fase para LUA_PINCH_FUNCTION de workspace-swipe.lua."""

    phase: str
    dx: float
    dy: float
    time_ms: int
    cancelled: bool = False


class PinchSwipeForwarder:
    """Convierte los pinch de tres dedos en fases start, update y finish.

    El start sale con el primer movimiento (no con el begin de libinput, que
    no trae delta) y el finish solo si hubo start. Los pinch con otra cantidad
    de dedos se ignoran enteros. Si la escala se aleja de 1 más que
    scale_limit, es un pellizco de verdad: se cancela y se ignora el resto.
    """

    def __init__(self, finger_count: int = SWIPE_FINGER_COUNT, scale_limit: float = PINCH_SCALE_LIMIT) -> None:
        self._finger_count = finger_count
        self._scale_limit = scale_limit
        self._tracking = False
        self._started = False

    @property
    def tracking(self) -> bool:
        """Si hay un pinch de tres dedos en curso."""
        return self._tracking

    def handle(self, event: PinchEvent) -> list[ForwardedPhase]:
        """Procesa un evento y devuelve las fases a mandar (puede no haber)."""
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
        """Cierra como cancelado un pinch que quedó sin end (no debería pasar)."""
        if not (self._tracking and self._started):
            return []
        return [ForwardedPhase(PHASE_FINISH, 0.0, 0.0, time_ms, cancelled=True)]


def coalesce_updates(phases: Iterable[ForwardedPhase]) -> list[ForwardedPhase]:
    """Junta updates seguidos en uno solo, sumando el movimiento.

    Si el servicio se atrasa (varios eventos esperando), Hyprland recibe un
    pedido por tanda en lugar de uno por evento, sin perder recorrido. El
    tiempo es el del último update, para que la velocidad salga bien.
    """
    merged: list[ForwardedPhase] = []
    for phase in phases:
        previous = merged[-1] if merged else None
        if phase.phase == PHASE_UPDATE and previous is not None and previous.phase == PHASE_UPDATE:
            merged[-1] = replace(previous, dx=previous.dx + phase.dx, dy=previous.dy + phase.dy, time_ms=phase.time_ms)
        else:
            merged.append(phase)
    return merged
