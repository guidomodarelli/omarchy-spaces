local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
-- Notices of Super and Alt being released, shared with window-cycle.lua
-- (spaces.lua passes it); loaded alone, it creates its own.
local modifier_release = ... or dofile(directory .. "/modifier-release.lua")
-- The overview lives in the gmodarelli.spaces shell plugin (Overview.qml), which
-- stays loaded inside omarchy-shell: every request travels as a Hyprland event
-- (custom>>...), which the shell already listens to, without starting a process.
local switcher_event = "omarchy-spaces-switcher"
local border_fields = dofile(directory .. "/window-frame.lua")
-- Adding, removing, reordering and renaming desktops from the overview's bar.
dofile(directory .. "/desktops.lua")
-- While the switcher is open, Hyprland uses this submap, so that no shortcut
-- with the modifier held (like Super + click, which moves windows in Omarchy)
-- grabs the click before it reaches the cards. Inside it, only the shortcuts
-- that cycle through the windows exist.
local overview_submap = "omarchy-spaces-overview"
hl.layer_rule({ match = { namespace = "^omarchy-spaces-preview$" }, no_anim = true, animation = "none" })
-- The view follows the finger by itself. Hyprland's own fade would leave it
-- see-through while it opens, with the real windows showing behind.
hl.layer_rule({ match = { namespace = "^omarchy-spaces-overview$" }, no_anim = true, animation = "none" })
-- Holding Tab cycles through the windows: it waits hold_delay_ms and then
-- advances one every hold_interval_ms. Keyboard repeat (40 per second) would
-- be too fast to see each window.
local hold_delay_ms = 400
local hold_interval_ms = 300
-- The switcher's two modes and their shortcuts. Releasing the modifier that
-- opened one (Super or Alt) ends the gesture; the plugin decides what that
-- means (lib/switcher.js).
-- grid: every window on the same background, like Mission Control on a Mac.
-- Super + Tab once and released leaves it open, like three fingers up, to
-- pick with the mouse or the keyboard; holding Super, each Tab marks the next
-- window and releasing Super picks it. Super + Tab replaces Omarchy's "next
-- desktop" (Ctrl + Super + arrows still switch desktops), and Alt + Tab
-- switches windows in order of use, with no effect (window-cycle.lua).
-- single: one window at a time, in place; releasing Alt picks it.
-- direction: 1 advances to the next window and -1 goes back to the previous
-- one; Super + Shift + Tab walks the grid backwards and continues the same
-- gesture as Super + Tab.
local modes = {
  { name = "grid", keys = "SUPER + TAB", modifier = "SUPER", direction = 1, description = "Show the windows on this desktop" },
  { name = "grid", keys = "SUPER + SHIFT + TAB", modifier = "SUPER", direction = -1, description = "Show the windows on this desktop, backwards" },
  { name = "single", keys = "ALT + grave", modifier = "ALT", direction = 1, description = "Elegir una ventana al soltar Alt, cancelar con Escape" },
  { name = "single", keys = "ALT + SHIFT + grave", modifier = "ALT", direction = -1, description = "Elegir la ventana anterior al soltar Alt" },
}
local serial = 0
local steps = 0
local gesture_id
local preview_id
local gesture_mode
local gesture_direction = 1
-- Modifier held for the gesture in progress ("SUPER" or "ALT"): only its
-- release confirms. Releasing the other one (for example left Alt, which also
-- has dictation, during Super + Tab) leaves the gesture open.
local gesture_modifier
local function send(finish)
  serial = math.max(serial + 1, os.time() * 1000000 + math.floor(os.clock() * 1000) % 1000000)
  gesture_id = gesture_id or serial
  preview_id = gesture_mode == "single" and gesture_id or nil
  local message = string.format("%s gesture %.0f %.0f %d %s %s", switcher_event, serial, gesture_id, steps,
    tostring(finish), gesture_mode)
  if preview_id == serial and not finish then message = message .. " " .. table.concat({ border_fields() }, " ") end
  hl.dispatch(hl.dsp.event(message))
end

-- A Tab outside the submap, or in another mode, starts a new gesture. Hyprland
-- does not fire the modifier-release shortcut if a mouse button was released in the
-- meantime, so after picking with a click confirm() does not run: the switcher
-- leaves the submap on its own and the half-finished gesture is discarded
-- here.
local function step(mode, direction, modifier)
  if hl.get_current_submap() ~= overview_submap or mode ~= gesture_mode then
    steps = 0
    gesture_id = nil
    gesture_mode = mode
    hl.dispatch(hl.dsp.submap(overview_submap))
  end
  gesture_modifier = modifier
  gesture_direction = direction
  steps = steps + direction
  send(false)
end

local hold_timer
hold_timer = hl.timer(function()
  if hl.get_current_submap() ~= overview_submap then
    hold_timer:set_enabled(false)
    return
  end
  -- set_timeout only sets the next firing; enabling the timer again waits
  -- hold_delay_ms, the value it was created with.
  hold_timer:set_timeout(hold_interval_ms)
  step(gesture_mode, gesture_direction, gesture_modifier)
end, { timeout = hold_delay_ms, type = "repeat" })
hold_timer:set_enabled(false)

local function release_tab() hold_timer:set_enabled(false) end

local function reset_gesture()
  hold_timer:set_enabled(false)
  if hl.get_current_submap() == overview_submap then hl.dispatch(hl.dsp.submap("reset")) end
  steps = 0
  gesture_id = nil
end

-- Un clic o un gesto táctil pueden cerrar la grilla sin soltar Super.
-- El mensaje de Quickshell puede llegar después de iniciar otro gesto.
function _G.omarchy_spaces_finish_grid(identifier)
  if gesture_id and gesture_mode == "grid" and gesture_id == identifier then reset_gesture() end
end

-- Una sola operación sobre la ventana elegida. La capa sigue cubriéndola
-- hasta que el compositor haya cambiado el foco y el orden de apilado.
function _G.omarchy_spaces_finish_preview(identifier, address, workspace_id)
  if identifier ~= preview_id then return end
  preview_id = nil
  if gesture_id == identifier then reset_gesture() end
  if not address then return end
  local workspace = hl.get_active_workspace()
  local window = hl.get_window("address:" .. address)
  if workspace and workspace.id == workspace_id and window and window.mapped and not window.hidden
      and window.workspace and window.workspace.id == workspace_id then
    hl.dispatch(hl.dsp.focus({ window = window }))
    hl.dispatch(hl.dsp.window.alter_zorder({ window = window, mode = "top" }))
  end
  hl.dispatch(hl.dsp.event(string.format("%s picked %.0f", switcher_event, identifier)))
end

local function confirm(modifier)
  if not gesture_id or modifier ~= gesture_modifier then return end
  send(true)
  reset_gesture()
end

-- Ctrl + Super + up arrow, like Ctrl + up arrow on a Mac: opens the grid with
-- the desktops bar enlarged (or closes it). It pairs with Ctrl + Super + the
-- side arrows, which switch desktops.
o.bind("SUPER + CTRL + UP", "Show desktops and windows (Mission Control)", function()
  hl.dispatch(hl.dsp.event(switcher_event .. " mission-control"))
end)

-- Hyprland looks up a released key's shortcut in the submap that was active
-- when it was pressed: that is why releasing Tab is a universal shortcut and
-- not a submap one. Releasing Tab stops the cycling even if the modifier is
-- no longer held.
local release_options = { release = true, ignore_mods = true, non_consuming = true, transparent = true, submap_universal = true }

for _, mode in ipairs(modes) do
  local function press_tab()
    step(mode.name, mode.direction, mode.modifier)
    hold_timer:set_enabled(true)
  end

  o.rebind(mode.keys, mode.description, press_tab)
  hl.define_submap(overview_submap, function()
    hl.bind(mode.keys, press_tab, { description = mode.description })
  end)
  o.bind(mode.keys, "Stop cycling through windows", release_tab, release_options)
end

hl.define_submap(overview_submap, function()
  hl.bind("Escape", function()
    -- Tanto Super como Alt retienen el teclado hasta que termina el gesto.
    if not gesture_id then return end
    hl.dispatch(hl.dsp.event(string.format("%s cancel %.0f", switcher_event, gesture_id)))
    preview_id = nil
    reset_gesture()
  end, { ignore_mods = true, description = "Cancelar la selección de ventana" })
end)

-- Releasing the modifier that opened the switcher focuses the marked window.
modifier_release.on_release(confirm)

-- Three fingers up on the touchpad opens the grid like Mission Control: the
-- windows leave their place on screen and follow the finger to their card.
-- Three fingers down closes it, following the finger, like on a Mac.
-- It replaces Omarchy's gesture that opened the Quake console (still on
-- Super + `); three fingers down still opens Omarchy's menu when the grid is
-- not open. Each movement travels as a Hyprland event (custom>>...), which
-- Quickshell already listens to on its socket: launching a `quickshell ipc`
-- per movement could not keep up with the finger.
local swipe_event = "omarchy-spaces-overview"
-- Namespace of the switcher's layer (WlrLayershell.namespace in the QML).
local overview_layer_namespace = "omarchy-spaces-overview"
-- Al elevar un grupo solo la última ventana recibe el teclado. El historial
-- de foco no basta para reconstruir el orden de las demás al cancelar.
function _G.omarchy_spaces_overview_stack(workspace_id, serial)
  local workspace = hl.get_workspace(workspace_id)
  if not workspace then return end
  local stack = { swipe_event, "stack", serial }
  for _, window in ipairs(workspace:get_windows()) do
    if window.mapped and not window.hidden then table.insert(stack, window.address) end
  end
  hl.dispatch(hl.dsp.event(table.concat(stack, " ")))
end
local omarchy_menu_shortcut = "omarchy:menu.root"
-- Travel, in gesture units, that takes the grid from closed to open; on the
-- order of Hyprland's gestures (the Quake console uses 150, closing 200).
local swipe_distance = 200

local function overview_open()
  for _, layer in ipairs(hl.get_layers({ namespace = overview_layer_namespace }) or {}) do
    if layer.mapped ~= false then return true end
  end
  return false
end

-- Creates the callbacks of a swipe. direction is "up" or "down"; progress is
-- the distance traveled in that direction, from 0 to 1. Going up, the
-- touchpad's y coordinate decreases. on_idle_finish runs on release when the
-- gesture did not belong to the switcher (down with the grid closed).
local function swipe_action(direction, applies, on_idle_finish)
  local sign = direction == "up" and -1 or 1
  local travel = 0
  local active = false

  local function emit(phase)
    local progress = math.max(0, math.min(1, travel / swipe_distance))
    hl.dispatch(hl.dsp.event(string.format("%s %s %s %.3f", swipe_event, direction, phase, progress)))
  end

  local function add_delta(event)
    local delta = event and event.delta
    if delta and delta.y then travel = travel + sign * delta.y end
  end

  return {
    start = function(event)
      travel = 0
      active = applies()
      if not active then return end
      add_delta(event)
      emit("start")
    end,
    update = function(event)
      if not active then return end
      add_delta(event)
      emit("update")
    end,
    finish = function(event)
      if not active then
        -- Like Omarchy's original gesture, which ran on release even if cancelled.
        if on_idle_finish then on_idle_finish() end
        return
      end
      active = false
      emit(event and event.cancelled and "cancel" or "finish")
    end,
  }
end

hl.gesture({ fingers = 3, direction = "up", action = "unset" })
hl.gesture({ fingers = 3, direction = "up", action = swipe_action("up", function() return true end) })
hl.gesture({ fingers = 3, direction = "down", action = "unset" })
hl.gesture({
  fingers = 3,
  direction = "down",
  action = swipe_action("down", overview_open, function()
    hl.dispatch(hl.dsp.global(omarchy_menu_shortcut))
  end),
})
