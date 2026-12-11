local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
-- The overview lives in the gmodarelli.spaces shell plugin (Overview.qml), which
-- stays loaded inside omarchy-shell: every request travels as a Hyprland event
-- (custom>>...), which the shell already listens to, without starting a process.
local switcher_event = "omarchy-spaces-switcher"
-- Adding, removing, reordering and renaming desktops from the overview's bar.
dofile(directory .. "/desktops.lua")
-- While the switcher is open, Hyprland uses this submap, so that no shortcut
-- with the modifier held (like Super + click, which moves windows in Omarchy)
-- grabs the click before it reaches the cards. Inside it, only the shortcuts
-- that cycle through the windows exist.
local overview_submap = "omarchy-spaces-overview"
-- Holding Tab cycles through the windows: it waits hold_delay_ms and then
-- advances one every hold_interval_ms. Keyboard repeat (40 per second) would
-- be too fast to see each window.
local hold_delay_ms = 400
local hold_interval_ms = 300
-- The switcher's two modes and their shortcuts, with Alt like on Windows
-- (Super + Tab and Super + ` stay with Omarchy: next desktop and Quake
-- console).
-- grid: one card per window, each showing the desktop in miniature.
-- single: one window at a time, in place. Both are confirmed by releasing Alt.
-- direction: 1 advances to the next window and -1 goes back to the previous
-- one; Alt + Shift + Tab walks the grid backwards and continues the same
-- gesture as Alt + Tab.
local modes = {
  { name = "grid", keys = "ALT + TAB", direction = 1, description = "Show the windows on this desktop" },
  { name = "grid", keys = "ALT + SHIFT + TAB", direction = -1, description = "Show the windows on this desktop, backwards" },
  { name = "single", keys = "ALT + grave", direction = 1, description = "Cycle through the windows on this desktop one at a time" },
}
-- Omarchy's Alt + Tab (move to the next window and bring it to the front)
-- becomes Alt + Escape, like on Windows, and Alt + Shift + Tab becomes Alt +
-- Shift + Escape. They are registered before the modes because o.rebind of
-- Alt + Tab and Alt + Shift + Tab deletes both Omarchy shortcuts on each key.
local window_cycle_bindings = {
  { keys = "ALT + ESCAPE", description = "Focus on next window", dispatcher = hl.dsp.window.cycle_next() },
  { keys = "ALT + ESCAPE", description = "Reveal active window on top", dispatcher = hl.dsp.window.bring_to_top() },
  { keys = "ALT + SHIFT + ESCAPE", description = "Reveal active window on top", dispatcher = hl.dsp.window.alter_zorder({ mode = "bottom" }) },
  { keys = "ALT + SHIFT + ESCAPE", description = "Focus on previous window", dispatcher = hl.dsp.window.cycle_next({ next = false }) },
}
local serial = 0
local steps = 0
local gesture_id
local gesture_mode
local gesture_direction = 1
local function send(finish)
  serial = math.max(serial + 1, os.time() * 1000000 + math.floor(os.clock() * 1000) % 1000000)
  gesture_id = gesture_id or serial
  hl.dispatch(hl.dsp.event(string.format("%s gesture %.0f %.0f %d %s %s", switcher_event, serial, gesture_id, steps,
    tostring(finish), gesture_mode)))
end

-- A Tab outside the submap, or in another mode, starts a new gesture. Hyprland
-- does not fire the Alt-release shortcut if a mouse button was released in the
-- meantime, so after picking with a click confirm() does not run: the switcher
-- leaves the submap on its own and the half-finished gesture is discarded
-- here.
local function step(mode, direction)
  if hl.get_current_submap() ~= overview_submap or mode ~= gesture_mode then
    steps = 0
    gesture_id = nil
    gesture_mode = mode
    hl.dispatch(hl.dsp.submap(overview_submap))
  end
  gesture_direction = direction
  steps = steps + direction
  send(false)
end

local hold_timer
hold_timer = hl.timer(function()
  -- set_timeout only sets the next firing; enabling the timer again waits
  -- hold_delay_ms, the value it was created with.
  hold_timer:set_timeout(hold_interval_ms)
  step(gesture_mode, gesture_direction)
end, { timeout = hold_delay_ms, type = "repeat" })
hold_timer:set_enabled(false)

local function release_tab() hold_timer:set_enabled(false) end

local function confirm()
  hold_timer:set_enabled(false)
  if hl.get_current_submap() == overview_submap then hl.dispatch(hl.dsp.submap("reset")) end
  -- With no gesture (Alt alone, no Tab) there is nothing to confirm. With a
  -- gesture, steps can return to 0 (Tab, then Shift + Tab): that is the
  -- starting window.
  if not gesture_id then return end
  send(true)
  steps = 0
  gesture_id = nil
end


-- Ctrl + Super + up arrow, like Ctrl + up arrow on a Mac: opens the grid with
-- the desktops bar enlarged (or closes it). It pairs with Ctrl + Super + the
-- side arrows, which switch desktops.
o.bind("SUPER + CTRL + UP", "Show desktops and windows (Mission Control)", function()
  hl.dispatch(hl.dsp.event(switcher_event .. " mission-control"))
end)

-- Hyprland looks up a released key's shortcut in the submap that was active
-- when it was pressed: that is why releasing Tab is a universal shortcut and
-- not a submap one. Releasing Tab stops the cycling even if Alt is no longer
-- held.
local release_options = { release = true, ignore_mods = true, non_consuming = true, transparent = true, submap_universal = true }

for _, binding in ipairs(window_cycle_bindings) do
  o.bind(binding.keys, binding.description, binding.dispatcher)
end

for _, mode in ipairs(modes) do
  local function press_tab()
    step(mode.name, mode.direction)
    hold_timer:set_enabled(true)
  end

  o.rebind(mode.keys, mode.description, press_tab)
  hl.define_submap(overview_submap, function()
    hl.bind(mode.keys, press_tab, { description = mode.description })
  end)
  o.bind(mode.keys, "Stop cycling through windows", release_tab, release_options)
end

-- Releasing Alt cannot be a plain release shortcut: if Alt is released while
-- Tab is still held (both keys at once), Hyprland sees an extra key and the
-- shortcut only half matches, so it never fires. Instead, pressing Alt asks
-- Hyprland to call this same shortcut again when that key is released,
-- regardless of which other keys are still held: the global dispatcher does
-- it, and here it notifies no app because none registered
-- alt_release_shortcut. Each key's second call is its release. o.bind is used
-- and not o.rebind: holding left Alt already has dictation.
local alt_release_shortcut = "omarchy-spaces:alt-release"
local alt_options = { non_consuming = true, transparent = true, ignore_mods = true, submap_universal = true }

for _, key in ipairs({ "Alt_L", "Alt_R" }) do
  local held = false
  o.bind("ALT + " .. key, "Focus the selected window when Alt is released", function()
    if held then
      held = false
      confirm()
      return
    end
    held = true
    hl.dispatch(hl.dsp.global(alt_release_shortcut))
  end, alt_options)
end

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
