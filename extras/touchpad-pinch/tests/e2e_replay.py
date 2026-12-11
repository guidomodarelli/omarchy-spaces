#!/usr/bin/env python3
"""Prueba de punta a punta del swipe de escritorio con gestos reales grabados.

Reproduce una grabación de libinput record (por defecto
fixtures/swipes-tres-dedos.yml.xz) con libinput replay, que crea un touchpad
virtual idéntico. Mientras tanto escucha la clasificación de libinput y los
eventos de workspace-swipe.lua en Hyprland, y verifica que cada gesto
horizontal de tres dedos, también los que libinput toma como pinch, haya
movido la tira y cambiado de escritorio cuando correspondía.

Necesita: una sesión de Hyprland con workspace-swipe.lua y el servicio
workspace_swipe_pinch.py corriendo, libinput-tools, la regla udev de los
touchpads y root para libinput replay (lo pide con pkexec). Mueve los
escritorios de la pantalla mientras dura (~1 minuto). No es parte de unittest.

Uso: python3 -I e2e_replay.py [grabacion.yml[.xz]] [--dump resultado.json]
Con --dump guarda cada gesto y cada swipe de Lua, para analizar una falla.
Sale con 0 si todo salió bien, 1 si algún gesto falló y 2 si no pudo correr.
"""

from __future__ import annotations

import json
import lzma
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
from dataclasses import asdict, dataclass, field
from pathlib import Path

TESTS_DIRECTORY = Path(__file__).resolve().parent
sys.path.insert(0, str(TESTS_DIRECTORY))
sys.path.insert(0, str(TESTS_DIRECTORY.parent))

import console_style  # noqa: E402
from constants import PINCH_SCALE_LIMIT  # noqa: E402

DEFAULT_RECORDING = TESTS_DIRECTORY / "fixtures" / "swipes-tres-dedos.yml.xz"
SWIPE_EVENT = "omarchy-spaces-slide"
START_WORKSPACE_SLOT = 5
# Recorrido (unidades del gesto) desde el que un swipe hacia un escritorio que
# existe tiene que cambiar sí o sí: la mitad de un escritorio (300 unidades).
MUST_COMMIT_TRAVEL = 150
# Un start de Lua pertenece al último gesto que empezó en libinput antes que
# él (con este margen por la latencia entre los dos listeners) y como mucho
# MATCH_MAXIMUM_DELAY_SECONDS después.
MATCH_TOLERANCE_SECONDS = 0.05
MATCH_MAXIMUM_DELAY_SECONDS = 0.3
# Un gesto con menos recorrido que esto puede no llegar a empezar un swipe en
# Hyprland (umbral de libinput y de Hyprland): si no empezó, no es falla.
MINIMUM_SWIPE_TRAVEL = 50
SETTLE_SECONDS = 2.0
PINCH_SERVICE_PATTERN = "workspace_swipe_pinch.py"

EXIT_OK, EXIT_FAILED, EXIT_CANNOT_RUN = 0, 1, 2

PALETTE = {"step": (110, 170, 255), "ok": (80, 200, 120), "fail": (240, 90, 90), "warn": (240, 190, 80),
           "dim": (140, 140, 150)}
SYMBOLS = {"ok": "+", "fail": "x", "warn": "!", "step": ">"}
COLOR_DEPTH = console_style.color_depth(sys.stdout)


def paint(text: str, role: str) -> str:
    if COLOR_DEPTH == console_style.DEPTH_PLAIN:
        return text
    return f"{console_style.foreground(PALETTE[role], COLOR_DEPTH)}{text}\x1b[0m"


def say(role: str, text: str) -> None:
    print(f"{paint(SYMBOLS.get(role, ' '), role)} {text}", flush=True)


def step(number: int, total: int, title: str) -> None:
    print(paint(f"[{number}/{total}] {title}", "step"), flush=True)


@dataclass
class Gesture:
    kind: str
    begin: float
    dx: float = 0.0
    dy: float = 0.0
    scale_deviation: float = 0.0
    cancelled: bool = False
    end: float = 0.0
    deltas: list[float] = field(default_factory=list)


@dataclass
class LuaSwipe:
    token: str
    time: float
    current: int
    previous: int
    following: int
    target: int | None = None


@dataclass
class Collected:
    gestures: list[Gesture] = field(default_factory=list)
    swipes: dict[str, LuaSwipe] = field(default_factory=dict)
    virtual_nodes: set[str] = field(default_factory=set)


def listen_hyprland(collected: Collected, stop: threading.Event, replay_started: threading.Event) -> None:
    path = Path(os.environ["XDG_RUNTIME_DIR"]) / "hypr" / os.environ["HYPRLAND_INSTANCE_SIGNATURE"] / ".socket2.sock"
    with socket.socket(socket.AF_UNIX) as connection:
        connection.connect(str(path))
        connection.settimeout(0.2)
        buffer = b""
        while not stop.is_set():
            try:
                data = connection.recv(65536)
            except socket.timeout:
                continue
            if not data:
                return
            buffer += data
            *lines, buffer = buffer.split(b"\n")
            for line in lines:
                text = line.decode(errors="replace")
                if not (replay_started.is_set() and text.startswith(f"custom>>{SWIPE_EVENT} ")):
                    continue
                parts = text.split(" ")
                if parts[1] == "start":
                    collected.swipes[parts[2]] = LuaSwipe(parts[2], time.monotonic(), int(parts[3]), int(parts[4]), int(parts[5]))
                elif parts[1] == "finish" and parts[2] in collected.swipes:
                    collected.swipes[parts[2]].target = int(parts[3])


# libinput debug-events agrega un contador antes del tiempo cuando el evento se
# repite ("GESTURE_SWIPE_UPDATE      2  +5.780s"): es opcional.
GESTURE_LINE = re.compile(r"^\s*-?(?P<node>event\d+)\s+GESTURE_(?P<kind>SWIPE|PINCH)_(?P<stage>BEGIN|UPDATE|END)"
                          r"\s+(?:\d+\s+)?\+[\d.]+s\s+(?P<fingers>\d+)(?P<rest>.*)$")
DELTA = re.compile(r"(-?[\d.]+)/\s*(-?[\d.]+) \(")
SCALE = re.compile(r"unaccelerated\)\s+([\d.]+) @")


@dataclass(frozen=True)
class GestureLine:
    """Una línea de gesto de libinput debug-events, ya interpretada."""

    node: str
    kind: str
    stage: str
    fingers: int
    dx: float = 0.0
    dy: float = 0.0
    scale: float | None = None
    cancelled: bool = False


def parse_gesture_line(line: str) -> GestureLine | None:
    """Interpreta una línea de gesto de libinput debug-events; None si no es una."""
    match = GESTURE_LINE.match(line)
    if not match:
        return None
    rest = match["rest"]
    delta = DELTA.search(rest)
    scale = SCALE.search(rest)
    return GestureLine(match["node"], match["kind"], match["stage"], int(match["fingers"]),
                       float(delta.group(1)) if delta else 0.0, float(delta.group(2)) if delta else 0.0,
                       float(scale.group(1)) if scale else None, "cancelled" in rest)


def listen_libinput(process: subprocess.Popen, collected: Collected, replay_started: threading.Event) -> None:
    current: dict[str, Gesture] = {}
    for line in process.stdout:
        if replay_started.is_set() and "DEVICE_ADDED" in line:
            collected.virtual_nodes.add(line.split()[0].lstrip("-"))
        parsed = parse_gesture_line(line)
        if not parsed or parsed.node not in collected.virtual_nodes or parsed.fingers != 3:
            continue
        node = parsed.node
        if parsed.stage == "BEGIN":
            current[node] = Gesture(parsed.kind, time.monotonic())
        elif node in current and parsed.stage == "UPDATE":
            gesture = current[node]
            gesture.dx += parsed.dx
            gesture.dy += parsed.dy
            gesture.deltas.append(round(parsed.dx, 1))
            if parsed.scale is not None:
                gesture.scale_deviation = max(gesture.scale_deviation, abs(parsed.scale - 1))
        elif node in current and parsed.stage == "END":
            gesture = current.pop(node)
            gesture.cancelled = parsed.cancelled
            gesture.end = time.monotonic()
            collected.gestures.append(gesture)


def open_recording(path: Path, directory: Path) -> Path:
    if path.suffix != ".xz":
        return path
    target = directory / path.stem
    with lzma.open(path, "rt") as source, open(target, "w", encoding="utf-8") as destination:
        shutil.copyfileobj(source, destination)
    return target


def check_requirements() -> list[str]:
    problems = []
    if not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        problems.append("no hay una sesión de Hyprland (falta HYPRLAND_INSTANCE_SIGNATURE)")
    for command in ("libinput", "pkexec", "hyprctl", "stdbuf"):
        if not shutil.which(command):
            problems.append(f"falta el comando {command}")
    running = subprocess.run(["pgrep", "-f", PINCH_SERVICE_PATTERN], capture_output=True, text=True)
    if running.returncode != 0:
        problems.append("el servicio workspace_swipe_pinch.py no está corriendo (recargar Hyprland lo arranca)")
    return problems


def evaluate(collected: Collected) -> tuple[dict[str, int], list[str]]:
    """Empareja cada gesto con el swipe de Lua y devuelve totales y fallas."""
    totals = {"swipe": 0, "pinch rescatado": 0, "pellizco real ignorado": 0, "vertical": 0, "borde": 0, "mínimo": 0}
    failures: list[str] = []
    gestures = sorted(collected.gestures, key=lambda gesture: gesture.begin)
    owners: dict[int, LuaSwipe] = {}
    for swipe in sorted(collected.swipes.values(), key=lambda swipe: swipe.time):
        earlier = [index for index, gesture in enumerate(gestures)
                   if gesture.begin <= swipe.time + MATCH_TOLERANCE_SECONDS
                   and swipe.time - gesture.begin <= MATCH_MAXIMUM_DELAY_SECONDS]
        if earlier and earlier[-1] not in owners:
            owners[earlier[-1]] = swipe
    for index, gesture in enumerate(gestures):
        label = f"{gesture.kind.lower()} dx={gesture.dx:+.0f} dy={gesture.dy:+.0f}"
        if abs(gesture.dy) >= abs(gesture.dx):
            totals["vertical"] += 1
            continue
        match = owners.get(index)
        if gesture.kind == "PINCH" and gesture.scale_deviation > PINCH_SCALE_LIMIT:
            totals["pellizco real ignorado"] += 1
            if match and match.target:
                failures.append(f"un pellizco real ({label}) cambió de escritorio")
            continue
        if match is None:
            if abs(gesture.dx) < MINIMUM_SWIPE_TRAVEL:
                totals["mínimo"] += 1
            else:
                failures.append(f"{label}: Lua no recibió el gesto")
            continue
        neighbor = match.previous if gesture.dx > 0 else match.following
        if not neighbor:
            totals["borde"] += 1
            if match.target:
                failures.append(f"{label}: cambió de escritorio desde el borde ({match.current})")
            continue
        totals["pinch rescatado" if gesture.kind == "PINCH" else "swipe"] += 1
        if abs(gesture.dx) >= MUST_COMMIT_TRAVEL and not gesture.cancelled and match.target != neighbor:
            failures.append(f"{label}: desde {match.current} tenía que ir a {neighbor} y fue a {match.target}")
    return totals, failures


def main(arguments: list[str]) -> int:
    dump_path = None
    if "--dump" in arguments:
        position = arguments.index("--dump")
        dump_path = Path(arguments[position + 1])
        del arguments[position:position + 2]
    recording = Path(arguments[0]) if arguments else DEFAULT_RECORDING
    print(paint("Prueba de punta a punta: swipe de escritorio con gestos reales", "step"))
    total_steps = 4

    step(1, total_steps, "Requisitos")
    problems = check_requirements() + ([] if recording.exists() else [f"no existe la grabación {recording}"])
    if problems:
        for problem in problems:
            say("fail", problem)
        return EXIT_CANNOT_RUN
    say("ok", f"grabación {recording.name}")

    step(2, total_steps, "Escuchar libinput y Hyprland")
    collected, stop, replay_started = Collected(), threading.Event(), threading.Event()
    with tempfile.TemporaryDirectory(prefix="e2e-swipe-") as directory:
        replay_file = open_recording(recording, Path(directory))
        listener = subprocess.Popen(["stdbuf", "-oL", "libinput", "debug-events"], stdout=subprocess.PIPE,
                                    stderr=subprocess.DEVNULL, text=True)
        threads = [threading.Thread(target=listen_hyprland, args=(collected, stop, replay_started), daemon=True),
                   threading.Thread(target=listen_libinput, args=(listener, collected, replay_started), daemon=True)]
        for thread in threads:
            thread.start()
        time.sleep(1.0)
        subprocess.run(["hyprctl", "dispatch", f"function() o.workspaces.focus({START_WORKSPACE_SLOT})() end"],
                       capture_output=True, check=False)
        say("ok", f"escuchando; escritorio de partida {START_WORKSPACE_SLOT}")

        step(3, total_steps, "Reproducir los gestos (pide la contraseña con pkexec)")
        replay_started.set()
        started = time.monotonic()
        result = subprocess.run(["pkexec", "libinput", "replay", "--replay-after", "1", "--once", str(replay_file)],
                                capture_output=True, text=True)
        time.sleep(SETTLE_SECONDS)
        stop.set()
        listener.terminate()
        listener.wait(timeout=5)
        if result.returncode != 0:
            say("fail", f"libinput replay salió con {result.returncode}: {result.stderr.strip()[-300:]}")
            return EXIT_CANNOT_RUN
        say("ok", f"reproducción terminada en {time.monotonic() - started:.0f} s; "
                  f"{len(collected.gestures)} gestos de tres dedos, {len(collected.swipes)} swipes en Lua")

    step(4, total_steps, "Verificar")
    if not collected.gestures:
        say("fail", "no se vio ningún gesto en el touchpad virtual")
        return EXIT_FAILED
    totals, failures = evaluate(collected)
    if dump_path:
        dump_path.write_text(json.dumps({"gestures": [asdict(gesture) for gesture in collected.gestures],
                                         "swipes": [asdict(swipe) for swipe in collected.swipes.values()]}, indent=1))
        say("ok", f"detalle guardado en {dump_path}")
    for name, count in totals.items():
        say("ok", f"{name}: {count}")
    for failure in failures:
        say("fail", failure)
    if failures:
        print(paint(f"Falló: {len(failures)} gestos no hicieron lo esperado.", "fail"))
        return EXIT_FAILED
    print(paint("Todo bien: cada gesto horizontal de tres dedos movió el escritorio como correspondía.", "ok"))
    return EXIT_OK


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
