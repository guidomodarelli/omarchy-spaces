"""Reads touchpad pinch gestures with libinput (via ctypes).

Opens only touchpads (udev's ID_INPUT_TOUCHPAD) with libinput's "path" backend,
and tracks the ones that connect and disconnect through a udev monitor. It does
not grab the device exclusively: Hyprland keeps reading it as usual, and this
libinput classifies each gesture with the same algorithm.

Opening /dev/input/event* without root requires the udev rule installed by
setup.sh (uaccess TAG for touchpads only).
"""

from __future__ import annotations

import ctypes
import ctypes.util
import errno
import logging
import os
from typing import Callable

from constants import (
    LIBINPUT_EVENT_GESTURE_PINCH_BEGIN,
    LIBINPUT_EVENT_GESTURE_PINCH_END,
    LIBINPUT_EVENT_GESTURE_PINCH_UPDATE,
    UDEV_EVENT_NODE_PREFIX,
    UDEV_SUBSYSTEM_INPUT,
    UDEV_TOUCHPAD_PROPERTY,
)
from gesture_forwarding import GESTURE_BEGIN, GESTURE_END, GESTURE_UPDATE, PinchEvent

LOGGER = logging.getLogger(__name__)

_PINCH_STAGES = {
    LIBINPUT_EVENT_GESTURE_PINCH_BEGIN: GESTURE_BEGIN,
    LIBINPUT_EVENT_GESTURE_PINCH_UPDATE: GESTURE_UPDATE,
    LIBINPUT_EVENT_GESTURE_PINCH_END: GESTURE_END,
}

_OpenRestricted = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_char_p, ctypes.c_int, ctypes.c_void_p)
_CloseRestricted = ctypes.CFUNCTYPE(None, ctypes.c_int, ctypes.c_void_p)


class _LibinputInterface(ctypes.Structure):
    _fields_ = [("open_restricted", _OpenRestricted), ("close_restricted", _CloseRestricted)]


class LibinputUnavailableError(RuntimeError):
    """libinput or libudev could not be loaded, or their contexts created."""


def _load_library(name: str) -> ctypes.CDLL:
    path = ctypes.util.find_library(name)
    if not path:
        raise LibinputUnavailableError(f"libinput_backend:_load_library failed: lib{name} not found")
    try:
        return ctypes.CDLL(path, use_errno=True)
    except OSError as error:
        raise LibinputUnavailableError(f"libinput_backend:_load_library failed: could not load {path}") from error


def _declare(library: ctypes.CDLL, name: str, restype, argtypes: list) -> None:
    function = getattr(library, name)
    function.restype = restype
    function.argtypes = argtypes


def _bind_libudev(udev: ctypes.CDLL) -> None:
    pointer, text, integer = ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int
    for name, restype, argtypes in (
        ("udev_new", pointer, []),
        ("udev_unref", pointer, [pointer]),
        ("udev_enumerate_new", pointer, [pointer]),
        ("udev_enumerate_add_match_subsystem", integer, [pointer, text]),
        ("udev_enumerate_add_match_property", integer, [pointer, text, text]),
        ("udev_enumerate_scan_devices", integer, [pointer]),
        ("udev_enumerate_get_list_entry", pointer, [pointer]),
        ("udev_enumerate_unref", pointer, [pointer]),
        ("udev_list_entry_get_next", pointer, [pointer]),
        ("udev_list_entry_get_name", text, [pointer]),
        ("udev_device_new_from_syspath", pointer, [pointer, text]),
        ("udev_device_get_devnode", text, [pointer]),
        ("udev_device_get_action", text, [pointer]),
        ("udev_device_get_property_value", text, [pointer, text]),
        ("udev_device_unref", pointer, [pointer]),
        ("udev_monitor_new_from_netlink", pointer, [pointer, text]),
        ("udev_monitor_filter_add_match_subsystem_devtype", integer, [pointer, text, text]),
        ("udev_monitor_enable_receiving", integer, [pointer]),
        ("udev_monitor_get_fd", integer, [pointer]),
        ("udev_monitor_receive_device", pointer, [pointer]),
        ("udev_monitor_unref", pointer, [pointer]),
    ):
        _declare(udev, name, restype, argtypes)


def _bind_libinput(libinput: ctypes.CDLL) -> None:
    pointer, integer, double = ctypes.c_void_p, ctypes.c_int, ctypes.c_double
    for name, restype, argtypes in (
        ("libinput_path_create_context", pointer, [ctypes.POINTER(_LibinputInterface), pointer]),
        ("libinput_path_add_device", pointer, [pointer, ctypes.c_char_p]),
        ("libinput_path_remove_device", None, [pointer]),
        ("libinput_get_fd", integer, [pointer]),
        ("libinput_dispatch", integer, [pointer]),
        ("libinput_get_event", pointer, [pointer]),
        ("libinput_unref", pointer, [pointer]),
        ("libinput_event_get_type", integer, [pointer]),
        ("libinput_event_destroy", None, [pointer]),
        ("libinput_event_get_gesture_event", pointer, [pointer]),
        ("libinput_event_gesture_get_time", ctypes.c_uint32, [pointer]),
        ("libinput_event_gesture_get_finger_count", integer, [pointer]),
        ("libinput_event_gesture_get_cancelled", integer, [pointer]),
        ("libinput_event_gesture_get_dx", double, [pointer]),
        ("libinput_event_gesture_get_dy", double, [pointer]),
        ("libinput_event_gesture_get_scale", double, [pointer]),
        ("libinput_device_ref", pointer, [pointer]),
        ("libinput_device_unref", pointer, [pointer]),
        ("libinput_device_get_name", ctypes.c_char_p, [pointer]),
        ("libinput_device_config_accel_is_available", integer, [pointer]),
        ("libinput_device_config_accel_set_speed", integer, [pointer, double]),
    ):
        _declare(libinput, name, restype, argtypes)


def _decode(value: bytes | None) -> str:
    return value.decode("utf-8", "replace") if value else ""


class TouchpadPinchSource:
    """libinput context with all touchpads, which delivers their pinches.

    Usage: call scan_touchpads() once, wait for libinput_fd or udev_fd to have
    data, and call read_pinch_events() or handle_udev_event() accordingly.
    close() releases everything.
    """

    def __init__(self, accel_speed: float = 0.0,
                 open_device: Callable[[str, int], int] | None = None) -> None:
        self._accel_speed = max(-1.0, min(1.0, accel_speed))
        self._open_device = open_device or os.open
        self._udev_library = _load_library("udev")
        self._libinput_library = _load_library("input")
        _bind_libudev(self._udev_library)
        _bind_libinput(self._libinput_library)
        # The callbacks must live as long as the context.
        self._interface = _LibinputInterface(_OpenRestricted(self._open_restricted),
                                             _CloseRestricted(self._close_restricted))
        self._open_failures: dict[str, int] = {}
        self._devices: dict[str, int] = {}
        self._udev = self._udev_library.udev_new()
        if not self._udev:
            raise LibinputUnavailableError("TouchpadPinchSource:__init__ failed: udev_new returned NULL")
        self._libinput = self._libinput_library.libinput_path_create_context(ctypes.byref(self._interface), None)
        if not self._libinput:
            self._udev_library.udev_unref(self._udev)
            raise LibinputUnavailableError("TouchpadPinchSource:__init__ failed: libinput_path_create_context returned NULL")
        self._monitor = self._create_monitor()

    # --- File descriptors to wait on -------------------------------------------

    @property
    def libinput_fd(self) -> int:
        return self._libinput_library.libinput_get_fd(self._libinput)

    @property
    def udev_fd(self) -> int:
        return self._udev_library.udev_monitor_get_fd(self._monitor)

    @property
    def device_nodes(self) -> list[str]:
        """Nodes of the touchpads currently open."""
        return sorted(self._devices)

    @property
    def open_failures(self) -> dict[str, int]:
        """Touchpads that could not be opened, with their errno."""
        return dict(self._open_failures)

    # --- libinput: opening and closing devices ---------------------------------

    def _open_restricted(self, path: bytes, flags: int, _user_data) -> int:
        node = _decode(path)
        try:
            descriptor = self._open_device(node, flags | os.O_CLOEXEC)
        except OSError as error:
            self._open_failures[node] = error.errno or errno.EIO
            return -(error.errno or errno.EIO)
        except Exception:  # noqa: BLE001 - an exception here would make ctypes return 0 (stdin) to libinput.
            LOGGER.exception("TouchpadPinchSource:_open_restricted failed: %s", node)
            self._open_failures[node] = errno.EIO
            return -errno.EIO
        self._open_failures.pop(node, None)
        return descriptor

    @staticmethod
    def _close_restricted(descriptor: int, _user_data) -> None:
        try:
            os.close(descriptor)
        except OSError as error:
            LOGGER.warning("TouchpadPinchSource:_close_restricted failed: fd %d: %s", descriptor, error)

    # --- udev: finding touchpads -----------------------------------------------

    def _create_monitor(self) -> int:
        monitor = self._udev_library.udev_monitor_new_from_netlink(self._udev, b"udev")
        if not monitor:
            raise LibinputUnavailableError("TouchpadPinchSource:_create_monitor failed: udev_monitor_new_from_netlink returned NULL")
        self._udev_library.udev_monitor_filter_add_match_subsystem_devtype(monitor, UDEV_SUBSYSTEM_INPUT.encode(), None)
        if self._udev_library.udev_monitor_enable_receiving(monitor) < 0:
            self._udev_library.udev_monitor_unref(monitor)
            raise LibinputUnavailableError("TouchpadPinchSource:_create_monitor failed: udev_monitor_enable_receiving")
        return monitor

    def _touchpad_node(self, device) -> str | None:
        """The /dev/input/eventN node if the udev device is a touchpad."""
        node = _decode(self._udev_library.udev_device_get_devnode(device))
        is_touchpad = _decode(self._udev_library.udev_device_get_property_value(
            device, UDEV_TOUCHPAD_PROPERTY.encode())) == "1"
        if is_touchpad and node.startswith(UDEV_EVENT_NODE_PREFIX):
            return node
        return None

    def scan_touchpads(self) -> list[str]:
        """Opens the connected touchpads and returns the nodes added."""
        enumerate_handle = self._udev_library.udev_enumerate_new(self._udev)
        added: list[str] = []
        try:
            self._udev_library.udev_enumerate_add_match_subsystem(enumerate_handle, UDEV_SUBSYSTEM_INPUT.encode())
            self._udev_library.udev_enumerate_add_match_property(enumerate_handle, UDEV_TOUCHPAD_PROPERTY.encode(), b"1")
            self._udev_library.udev_enumerate_scan_devices(enumerate_handle)
            entry = self._udev_library.udev_enumerate_get_list_entry(enumerate_handle)
            while entry:
                syspath = self._udev_library.udev_list_entry_get_name(entry)
                device = self._udev_library.udev_device_new_from_syspath(self._udev, syspath)
                if device:
                    node = self._touchpad_node(device)
                    self._udev_library.udev_device_unref(device)
                    if node and self.add_device(node):
                        added.append(node)
                entry = self._udev_library.udev_list_entry_get_next(entry)
        finally:
            self._udev_library.udev_enumerate_unref(enumerate_handle)
        return added

    def handle_udev_event(self) -> None:
        """Handles a udev notification: adds or removes a touchpad."""
        device = self._udev_library.udev_monitor_receive_device(self._monitor)
        if not device:
            return
        try:
            action = _decode(self._udev_library.udev_device_get_action(device))
            node = _decode(self._udev_library.udev_device_get_devnode(device))
            if action == "remove":
                self.remove_device(node)
            elif action == "add":
                touchpad = self._touchpad_node(device)
                if touchpad:
                    self.add_device(touchpad)
        finally:
            self._udev_library.udev_device_unref(device)

    def add_device(self, node: str) -> bool:
        """Adds a touchpad to the context. Returns whether it could be opened."""
        if node in self._devices:
            return True
        device = self._libinput_library.libinput_path_add_device(self._libinput, node.encode())
        if not device:
            reason = os.strerror(self._open_failures.get(node, errno.EIO))
            LOGGER.error(
                "TouchpadPinchSource:add_device failed: could not open %s (%s). If it is a permission "
                "problem, the touchpad uaccess udev rule is missing: run the omarchy_workspace_swipe_pinch step of setup.sh",
                node, reason)
            return False
        self._libinput_library.libinput_device_ref(device)
        self._devices[node] = device
        name = _decode(self._libinput_library.libinput_device_get_name(device))
        if self._libinput_library.libinput_device_config_accel_is_available(device):
            status = self._libinput_library.libinput_device_config_accel_set_speed(device, self._accel_speed)
            if status != 0:
                LOGGER.warning("TouchpadPinchSource:add_device: %s did not accept speed %.2f (status %d)",
                               node, self._accel_speed, status)
        LOGGER.info("Touchpad added: %s (%s), speed %.2f", node, name, self._accel_speed)
        return True

    def remove_device(self, node: str) -> None:
        """Removes a touchpad from the context (it was disconnected)."""
        device = self._devices.pop(node, None)
        if device is None:
            return
        self._libinput_library.libinput_path_remove_device(device)
        self._libinput_library.libinput_device_unref(device)
        LOGGER.info("Touchpad removed: %s", node)

    # --- Events ----------------------------------------------------------------

    def read_pinch_events(self) -> list[PinchEvent]:
        """Reads everything pending and returns only the pinch events."""
        if self._libinput_library.libinput_dispatch(self._libinput) < 0:
            LOGGER.warning("TouchpadPinchSource:read_pinch_events: libinput_dispatch failed")
        events: list[PinchEvent] = []
        while True:
            event = self._libinput_library.libinput_get_event(self._libinput)
            if not event:
                return events
            try:
                stage = _PINCH_STAGES.get(self._libinput_library.libinput_event_get_type(event))
                if stage is not None:
                    events.append(self._pinch_event(event, stage))
            finally:
                self._libinput_library.libinput_event_destroy(event)

    def _pinch_event(self, event, stage: str) -> PinchEvent:
        gesture = self._libinput_library.libinput_event_get_gesture_event(event)
        library = self._libinput_library
        return PinchEvent(
            stage=stage,
            finger_count=library.libinput_event_gesture_get_finger_count(gesture),
            dx=library.libinput_event_gesture_get_dx(gesture) if stage == GESTURE_UPDATE else 0.0,
            dy=library.libinput_event_gesture_get_dy(gesture) if stage == GESTURE_UPDATE else 0.0,
            time_ms=int(library.libinput_event_gesture_get_time(gesture)),
            cancelled=bool(library.libinput_event_gesture_get_cancelled(gesture)) if stage == GESTURE_END else False,
            scale=library.libinput_event_gesture_get_scale(gesture),
        )

    def close(self) -> None:
        """Closes the touchpads and releases libinput and udev."""
        for node in list(self._devices):
            self.remove_device(node)
        if self._libinput:
            self._libinput_library.libinput_unref(self._libinput)
            self._libinput = None
        if self._monitor:
            self._udev_library.udev_monitor_unref(self._monitor)
            self._monitor = None
        if self._udev:
            self._udev_library.udev_unref(self._udev)
            self._udev = None
