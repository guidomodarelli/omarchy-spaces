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
-- The switcher's two modes and their shortcuts. Each one is confirmed by
-- releasing the modifier that opened it (Super or Alt).
-- grid: one card per window, each showing the desktop in miniature. Super +
-- Tab replaces Omarchy's "next desktop" (Ctrl + Super + arrows still switch
-- desktops), and Alt + Tab stays with Omarchy: it moves to the next window and
-- brings it to the front, with no effect.
-- single: one window at a time, in place.
-- direction: 1 advances to the next window and -1 goes back to the previous
-- one; Super + Shift + Tab walks the grid backwards and continues the same
-- gesture as Super + Tab.
local modes = {
  { name = "grid", keys = "SUPER + TAB", direction = 1, description = "Show the windows on this desktop" },
  { name = "grid", keys = "SUPER + SHIFT + TAB", direction = -1, description = "Show the windows on this desktop, backwards" },
  { name = "single", keys = "ALT + grave", direction = 1, description = "Cycle through the windows on this desktop one at a time" },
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
-- does not fire the modifier-release shortcut if a mouse button was released in the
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
  -- With no gesture (the modifier alone, no Tab) there is nothing to confirm. With a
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
-- not a submap one. Releasing Tab stops the cycling even if the modifier is
-- no longer held.
local release_options = { release = true, ignore_mods = true, non_consuming = true, transparent = true, submap_universal = true }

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

-- Releasing the modifier cannot be a plain release shortcut: if it is
-- released while Tab is still held (both keys at once), Hyprland sees an extra
-- key and the shortcut only half matches, so it never fires. Instead, pressing
-- the modifier asks Hyprland to call this same shortcut again when that key is
-- released, regardless of which other keys are still held: the global
-- dispatcher does it, and here it notifies no app because none registered
-- modifier_release_shortcut. Each key's second call is its release. o.bind is
-- used and not o.rebind: holding left Alt already has dictation.
local modifier_release_shortcut = "omarchy-spaces:modifier-release"
local modifier_options = { non_consuming = true, transparent = true, ignore_mods = true, submap_universal = true }
local modifier_keys = {
  { modifier = "SUPER", key = "Super_L", name = "Super" },
  { modifier = "SUPER", key = "Super_R", name = "Super" },
  { modifier = "ALT", key = "Alt_L", name = "Alt" },
  { modifier = "ALT", key = "Alt_R", name = "Alt" },
}

for _, modifier_key in ipairs(modifier_keys) do
  local held = false
  o.bind(modifier_key.modifier .. " + " .. modifier_key.key,
    "Focus the selected window when " .. modifier_key.name .. " is released", function()
    if held then
      held = false
      confirm()
      return
    end
    held = true
    hl.dispatch(hl.dsp.global(modifier_release_shortcut))
  end, modifier_options)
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
