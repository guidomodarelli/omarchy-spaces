"""Constants for the service that rescues three-finger swipes that libinput
classifies as a pinch. See workspace_swipe_pinch.py."""

from __future__ import annotations

# Fingers in the desktop gesture (same as workspace-swipe.lua).
SWIPE_FINGER_COUNT = 3

# A three-finger pinch whose scale strays from 1 by more than this is a real
# pinch (the fingers move together or apart), not a misclassified swipe: it is
# cancelled. Measured with real gestures: the swipes libinput reads as a pinch
# fall between 0.81 and 1.09 (maximum deviation 0.19).
PINCH_SCALE_LIMIT = 0.3

# Global function in workspace-swipe.lua that receives each pinch phase.
LUA_PINCH_FUNCTION = "omarchy_spaces_slide_pinch"

# Phases understood by LUA_PINCH_FUNCTION.
PHASE_START = "start"
PHASE_UPDATE = "update"
PHASE_FINISH = "finish"
PHASES = (PHASE_START, PHASE_UPDATE, PHASE_FINISH)

# Event types from libinput.h (enum libinput_event_type).
LIBINPUT_EVENT_GESTURE_PINCH_BEGIN = 803
LIBINPUT_EVENT_GESTURE_PINCH_UPDATE = 804
LIBINPUT_EVENT_GESTURE_PINCH_END = 805

# Hyprland's response to a successful dispatch.
HYPRLAND_OK_RESPONSE = b"ok"
# Maximum time for Hyprland to answer a request on its socket.
HYPRLAND_SOCKET_TIMEOUT_SECONDS = 2.0
# Hyprland option holding the pointer speed that applies to touchpads: the
# service copies it so pinch deltas measure the same as the swipe deltas
# Hyprland receives.
HYPRLAND_SENSITIVITY_OPTION = "input:sensitivity"

# How often, with no gestures, to check that Hyprland is still running.
HYPRLAND_ALIVE_CHECK_SECONDS = 30.0

# udev property that marks touchpads, and its subsystem.
UDEV_SUBSYSTEM_INPUT = "input"
UDEV_TOUCHPAD_PROPERTY = "ID_INPUT_TOUCHPAD"
UDEV_EVENT_NODE_PREFIX = "/dev/input/event"

# Service log, in $XDG_STATE_HOME (defaults to ~/.local/state).
LOG_DIRECTORY_NAME = "omarchy-spaces"
LOG_FILE_NAME = "workspace-swipe-pinch.log"
