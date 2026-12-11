"""Constantes del servicio que rescata los swipes de tres dedos que libinput
clasifica como pellizco (pinch). Ver workspace_swipe_pinch.py."""

from __future__ import annotations

# Dedos del gesto de escritorio (el mismo de workspace-swipe.lua).
SWIPE_FINGER_COUNT = 3

# Un pinch de tres dedos cuya escala se aleja de 1 más que esto es un pellizco
# de verdad (los dedos se juntan o se separan), no un swipe mal clasificado: se
# cancela. Medido con gestos reales: los swipes que libinput toma como pinch
# quedan entre 0,81 y 1,09 (desvío máximo 0,19).
PINCH_SCALE_LIMIT = 0.3

# Función global de workspace-swipe.lua que recibe cada fase del pinch.
LUA_PINCH_FUNCTION = "omarchy_spaces_slide_pinch"

# Fases que entiende LUA_PINCH_FUNCTION.
PHASE_START = "start"
PHASE_UPDATE = "update"
PHASE_FINISH = "finish"
PHASES = (PHASE_START, PHASE_UPDATE, PHASE_FINISH)

# Tipos de evento de libinput.h (enum libinput_event_type).
LIBINPUT_EVENT_GESTURE_PINCH_BEGIN = 803
LIBINPUT_EVENT_GESTURE_PINCH_UPDATE = 804
LIBINPUT_EVENT_GESTURE_PINCH_END = 805

# Respuesta de Hyprland a un dispatch que salió bien.
HYPRLAND_OK_RESPONSE = b"ok"
# Tiempo máximo para que Hyprland responda un pedido por su socket.
HYPRLAND_SOCKET_TIMEOUT_SECONDS = 2.0
# Opción de Hyprland con la velocidad del puntero que aplica a los touchpads:
# el servicio la copia para que los deltas del pinch midan lo mismo que los
# del swipe que recibe Hyprland.
HYPRLAND_SENSITIVITY_OPTION = "input:sensitivity"

# Cada cuánto se revisa, sin gestos, si Hyprland sigue corriendo.
HYPRLAND_ALIVE_CHECK_SECONDS = 30.0

# Propiedad de udev que marca a los touchpads, y su subsistema.
UDEV_SUBSYSTEM_INPUT = "input"
UDEV_TOUCHPAD_PROPERTY = "ID_INPUT_TOUCHPAD"
UDEV_EVENT_NODE_PREFIX = "/dev/input/event"

# Log del servicio, en $XDG_STATE_HOME (por defecto ~/.local/state).
LOG_DIRECTORY_NAME = "omarchy-spaces"
LOG_FILE_NAME = "workspace-swipe-pinch.log"
