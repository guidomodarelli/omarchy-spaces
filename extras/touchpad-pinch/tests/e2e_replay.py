#!/usr/bin/env python3
"""End-to-end test of the desktop swipe using real recorded gestures.

Replays a libinput record recording (by default
fixtures/three-finger-swipes.yml.xz) with libinput replay, which creates an
identical virtual touchpad. Meanwhile it listens to libinput's classification
and to workspace-swipe.lua's events in Hyprland, and checks that every
horizontal three-finger gesture, including those libinput reads as a pinch,
moved the strip and switched desktops when it should have.

Requires: a Hyprland session with workspace-swipe.lua and the
workspace_swipe_pinch.py service running, libinput-tools, the touchpad udev
rule, and root for libinput replay (requested with pkexec). It moves the
screen's desktops while it runs (~1 minute). It is not part of unittest.

Usage: python3 -I e2e_replay.py [recording.yml[.xz]] [--dump result.json]
With --dump it saves every gesture and every Lua swipe, to analyze a failure.
Exits with 0 if everything went well, 1 if any gesture failed and 2 if it
could not run.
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

DEFAULT_RECORDING = TESTS_DIRECTORY / "fixtures" / "three-finger-swipes.yml.xz"
SWIPE_EVENT = "omarchy-spaces-slide"
START_WORKSPACE_SLOT = 5
# Travel (gesture units) from which a swipe toward an existing desktop must
# commit for sure: half a desktop (300 units).
MUST_COMMIT_TRAVEL = 150
# A Lua start belongs to the last gesture that began in libinput before it
# (with this margin for the latency between the two listeners) and at most
# MATCH_MAXIMUM_DELAY_SECONDS after.
MATCH_TOLERANCE_SECONDS = 0.05
MATCH_MAXIMUM_DELAY_SECONDS = 0.3
# A gesture with less travel than this may never start a swipe in Hyprland
# (libinput and Hyprland threshold): if it did not start, it is not a failure.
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


# libinput debug-events adds a counter before the time when the event repeats
# ("GESTURE_SWIPE_UPDATE      2  +5.780s"): it is optional.
GESTURE_LINE = re.compile(r"^\s*-?(?P<node>event\d+)\s+GESTURE_(?P<kind>SWIPE|PINCH)_(?P<stage>BEGIN|UPDATE|END)"
                          r"\s+(?:\d+\s+)?\+[\d.]+s\s+(?P<fingers>\d+)(?P<rest>.*)$")
DELTA = re.compile(r"(-?[\d.]+)/\s*(-?[\d.]+) \(")
SCALE = re.compile(r"unaccelerated\)\s+([\d.]+) @")


@dataclass(frozen=True)
class GestureLine:
    """A libinput debug-events gesture line, already parsed."""

    node: str
    kind: str
    stage: str
    fingers: int
    dx: float = 0.0
    dy: float = 0.0
    scale: float | None = None
    cancelled: bool = False


def parse_gesture_line(line: str) -> GestureLine | None:
    """Parses a libinput debug-events gesture line; None if it is not one."""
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
        problems.append("no Hyprland session (HYPRLAND_INSTANCE_SIGNATURE is missing)")
    for command in ("libinput", "pkexec", "hyprctl", "stdbuf"):
        if not shutil.which(command):
            problems.append(f"missing command {command}")
    running = subprocess.run(["pgrep", "-f", PINCH_SERVICE_PATTERN], capture_output=True, text=True)
    if running.returncode != 0:
        problems.append("the workspace_swipe_pinch.py service is not running (reloading Hyprland starts it)")
    return problems


def evaluate(collected: Collected) -> tuple[dict[str, int], list[str]]:
    """Pairs each gesture with the Lua swipe and returns totals and failures."""
    totals = {"swipe": 0, "rescued pinch": 0, "real pinch ignored": 0, "vertical": 0, "edge": 0, "minimum": 0}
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
            totals["real pinch ignored"] += 1
            if match and match.target:
                failures.append(f"a real pinch ({label}) switched desktops")
            continue
        if match is None:
            if abs(gesture.dx) < MINIMUM_SWIPE_TRAVEL:
                totals["minimum"] += 1
            else:
                failures.append(f"{label}: Lua did not receive the gesture")
            continue
        neighbor = match.previous if gesture.dx > 0 else match.following
        if not neighbor:
            totals["edge"] += 1
            if match.target:
                failures.append(f"{label}: switched desktops from the edge ({match.current})")
            continue
        totals["rescued pinch" if gesture.kind == "PINCH" else "swipe"] += 1
        if abs(gesture.dx) >= MUST_COMMIT_TRAVEL and not gesture.cancelled and match.target != neighbor:
            failures.append(f"{label}: from {match.current} it should have gone to {neighbor} and went to {match.target}")
    return totals, failures


def main(arguments: list[str]) -> int:
    dump_path = None
    if "--dump" in arguments:
        position = arguments.index("--dump")
        dump_path = Path(arguments[position + 1])
        del arguments[position:position + 2]
    recording = Path(arguments[0]) if arguments else DEFAULT_RECORDING
    print(paint("End-to-end test: desktop swipe with real gestures", "step"))
    total_steps = 4

    step(1, total_steps, "Requirements")
    problems = check_requirements() + ([] if recording.exists() else [f"recording {recording} does not exist"])
    if problems:
        for problem in problems:
            say("fail", problem)
        return EXIT_CANNOT_RUN
    say("ok", f"recording {recording.name}")

    step(2, total_steps, "Listen to libinput and Hyprland")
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
        say("ok", f"listening; starting desktop {START_WORKSPACE_SLOT}")

        step(3, total_steps, "Replay the gestures (asks for the password via pkexec)")
        replay_started.set()
        started = time.monotonic()
        result = subprocess.run(["pkexec", "libinput", "replay", "--replay-after", "1", "--once", str(replay_file)],
                                capture_output=True, text=True)
        time.sleep(SETTLE_SECONDS)
        stop.set()
        listener.terminate()
        listener.wait(timeout=5)
        if result.returncode != 0:
            say("fail", f"libinput replay exited with {result.returncode}: {result.stderr.strip()[-300:]}")
            return EXIT_CANNOT_RUN
        say("ok", f"replay finished in {time.monotonic() - started:.0f} s; "
                  f"{len(collected.gestures)} three-finger gestures, {len(collected.swipes)} swipes in Lua")

    step(4, total_steps, "Verify")
    if not collected.gestures:
        say("fail", "no gesture was seen on the virtual touchpad")
        return EXIT_FAILED
    totals, failures = evaluate(collected)
    if dump_path:
        dump_path.write_text(json.dumps({"gestures": [asdict(gesture) for gesture in collected.gestures],
                                         "swipes": [asdict(swipe) for swipe in collected.swipes.values()]}, indent=1))
        say("ok", f"details saved to {dump_path}")
    for name, count in totals.items():
        say("ok", f"{name}: {count}")
    for failure in failures:
        say("fail", failure)
    if failures:
        print(paint(f"Failed: {len(failures)} gestures did not do what was expected.", "fail"))
        return EXIT_FAILED
    print(paint("All good: every horizontal three-finger gesture moved the desktop as it should have.", "ok"))
    return EXIT_OK


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
