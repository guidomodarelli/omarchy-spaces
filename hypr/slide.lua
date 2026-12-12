-- Switch desktops like on a Mac: the whole desktop (background and windows)
-- slides and the neighboring one enters from the side, with a dark strip
-- between the two. Hyprland only slides the windows, with the background
-- still, so workspace-swipe.qml draws the slide in its own layer and the real
-- desktop switch happens at the end, underneath that layer.
--
-- - Three fingers sideways: the desktop follows the finger. As on a Mac,
--   fingers moving left bring the next desktop.
-- - Super + number, Super + Tab, Super + Shift + Tab, Super + Ctrl + Tab and
--   Ctrl + Super + arrows (like on Windows): the same slide to the
--   destination desktop.
-- - Like on a Mac, only desktops that already exist can be reached: a
--   shortcut, an arrow or a swipe toward a number with no desktop does
--   nothing, and moving a window to one does not create it. New desktops are
--   added from Mission Control (desktops.lua).
--
-- - libinput mistakes some three-finger swipes for a pinch, and those never
--   reach Hyprland's horizontal gesture. The workspace-swipe-pinch/ service
--   reads them from the touchpad and sends them to
--   workspace_swipe_pinch_function, which slides them just like a swipe.
--
-- Lua decides which desktop to go to (with Omarchy's per-monitor desktops,
-- 1-10 on each) and switches desktops; the QML only draws.
-- Lua -> QML travels as a Hyprland event (custom>>...); QML -> Lua, with
-- Hyprland.dispatch of a function that calls workspace_swipe_done_function.

-- The slide layer lives in the gmodarelli.spaces shell plugin (Slide.qml),
-- which stays loaded inside omarchy-shell.
local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
-- Optional touchpad helper (extras/touchpad-pinch): libinput reads some
-- three-finger swipes as a pinch, which never reaches Hyprland's horizontal
-- gesture; the helper reads them from the touchpad and forwards them to
-- workspace_swipe_pinch_function. It needs the udev rule installed by
-- extras/touchpad-pinch/install-udev-rule.sh; without it, it exits at once.
-- flock keeps a single helper across hyprland.start and config.reloaded.
local pinch_service = "'" .. (directory .. "/../extras/touchpad-pinch/workspace_swipe_pinch.py"):gsub("'", "'\\''") .. "'"
local start_pinch_service = 'flock -n "${XDG_RUNTIME_DIR:-/tmp}/omarchy-spaces-slide-pinch.lock" python3 -I '
  .. pinch_service

local swipe_event = "omarchy-spaces-slide"
-- With the desktops view open (workspace-overview.qml), it draws the switch
-- itself without closing, like Mission Control: it is notified with this event
-- (token from to) and calls workspace_swipe_done_function when it is ready.
local overview_switch_event = "omarchy-spaces-overview-switch"
-- Global that workspace-overview.qml sets to true when opened and false when closed.
local overview_visible_global = "omarchy_spaces_overview_visible"
-- Must match WlrLayershell.namespace in the QML.
local swipe_layer_namespace = "omarchy-spaces-slide"
-- Global function the QML calls when it finishes sliding.
local workspace_swipe_done_function = "omarchy_spaces_slide_done"
-- Global function the QML calls once it has captured the screen and the strip
-- covers it: Hyprland switches to the destination right away, under the strip,
-- so the bar shows each destination while it slides instead of at the end.
local workspace_swipe_commit_function = "omarchy_spaces_slide_commit"
-- Global function the pinch service (workspace_swipe_pinch.py) calls:
-- (phase, dx, dy, time_ms, cancelled), with phase start, update or finish.
local workspace_swipe_pinch_function = "omarchy_spaces_slide_pinch"
-- If the service stops sending a pinch midway (it exited), the gesture is
-- cancelled after this time, so the layer does not keep covering the screen.
local pinch_idle_timeout_ms = 1000
local slots = (o.workspaces and o.workspaces.slots) or 10
local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$") or "."
-- Which ids belong to each monitor (up to 16 desktops with a single monitor).
local range = dofile(directory .. "/range.lua")
-- Finger travel, in gesture units, that equals one whole desktop; Hyprland's
-- default (gestures:workspace_swipe_distance).
local swipe_distance = 300
-- On release, the switch completes if the desktop passed halfway or if the
-- finger was moving fast (in desktops per second) toward that side.
local commit_ratio = 0.5
local flick_speed = 1.2
local flick_minimum_offset = 0.05
-- A gesture shorter than this is a finger flick and, if it moved at all,
-- switches desktops. libinput usually delivers a quick flick in one or two
-- packets with the same timestamp, so speed cannot be measured.
local flick_max_duration_ms = 150
-- If the QML does not report that it finished (it is not running or failed),
-- the desktop is switched anyway after this time, so the shortcut is never
-- lost.
local fallback_ms = 1500

-- La orden más reciente puede cancelar un gesto horizontal aún sin confirmar.
local swipe = { active = false }
local serial = 0
-- Desktop switch waiting for the QML to finish sliding.
local pending

-- Runs a switch's commit unless Hyprland already switched to its destination
-- early (workspace_swipe_commit_function).
local function finish_switch(switch)
  if switch.target and switch.committed == switch.target then return end
  switch.commit()
end

local fallback_timer = hl.timer(function()
  if not pending then return end
  local switch = pending
  pending = nil
  finish_switch(switch)
end, { timeout = fallback_ms, type = "oneshot" })
fallback_timer:set_enabled(false)

local function emit(...)
  local fields = { swipe_event }
  for _, value in ipairs({ ... }) do table.insert(fields, tostring(value)) end
  hl.dispatch(hl.dsp.event(table.concat(fields, " ")))
end

local function overview_visible() return _G[overview_visible_global] == true end

local function wait_for_done(token, commit)
  pending = { token = token, commit = commit }
  fallback_timer:set_enabled(true)
end

-- Immediately finishes a switch that was being drawn, before starting another.
local function flush_pending()
  if not pending then return end
  fallback_timer:set_enabled(false)
  local switch = pending
  pending = nil
  finish_switch(switch)
end

_G[workspace_swipe_done_function] = function(token)
  if not pending or pending.token ~= tonumber(token) then return end
  fallback_timer:set_enabled(false)
  local switch = pending
  pending = nil
  finish_switch(switch)
end

_G[workspace_swipe_commit_function] = function(token, target)
  target = tonumber(target)
  if not pending or pending.token ~= tonumber(token) or not pending.target or pending.target ~= target then return end
  if pending.committed == target then return end
  pending.committed = target
  pending.commit()
end

-- First color of a Hyprland border (0xAARRGGBB) as a QML color (#AARRGGBB).
local function border_color(option)
  local gradient = hl.get_config(option)
  local color = type(gradient) == "table" and gradient.colors and gradient.colors[1]
  if type(color) == "number" then color = string.format("0x%08X", color) end
  if type(color) ~= "string" then return "#00000000" end
  return (color:gsub("^0[xX]", "#"))
end

-- What the QML needs to draw the window borders.
local function border_fields()
  return border_color("general.col.active_border"), border_color("general.col.inactive_border"),
    tonumber(hl.get_config("general.border_size")) or 0
end

local function regular(workspace) return workspace and workspace.id and workspace.id > 0 end

-- Position of a desktop within its monitor's range (1 = first).
local function slot_of(id) return id - range.first_of(id) + 1 end

-- Whether a desktop exists. Hyprland creates a desktop as soon as something
-- focuses it or moves a window to it, so every shortcut checks first.
local function exists(id)
  if not id then return false end
  for _, workspace in ipairs(hl.get_workspaces() or {}) do
    if regular(workspace) and workspace.id == id then return true end
  end
  return false
end

-- Desktop at position slot on the active monitor, like Super + number, if it
-- exists. The number keys reach the first ten; the arrows and swipes, all of
-- them.
local function slot_workspace(monitor, slot)
  if not monitor or slot < 1 or slot > range.capacity() then return nil end
  local id = o.workspaces.workspace_id(monitor, slot)
  return exists(id) and id or nil
end

-- Nearest existing desktop after (step 1) or before (step -1) id, within its
-- monitor's range and without wrapping, so a gap left by Hyprland (which
-- deletes an empty desktop when it stops being shown) is skipped.
local function existing_neighbor(id, step)
  local first, last = range.bounds(id)
  local candidate = id + step
  while candidate >= first and candidate <= last do
    if exists(candidate) then return candidate end
    candidate = candidate + step
  end
  return nil
end

local function focus_workspace(id)
  return function() hl.dispatch(hl.dsp.focus({ workspace = tostring(id) })) end
end

-- Desktop that relative shortcuts (arrows, Tab) count from: the destination
-- of the slide in progress, if any. Hyprland only switches desktops at the
-- end, and counting from the one it still shows would make a quick second key
-- target the same destination as the first and get lost.
local function origin_workspace()
  local workspace = hl.get_active_workspace()
  if pending and (pending.keyboard or pending.overview) and pending.target and regular(workspace) then
    return { id = pending.target, monitor = workspace.monitor }
  end
  return workspace
end

--- Keyboard shortcuts --------------------------------------------------------

-- Slides to target_id and then runs commit, the real desktop switch.
-- With no known destination, or if it is the current desktop, it switches
-- immediately. If another shortcut is still sliding, the same strip keeps going
-- to the new destination (like on a Mac) instead of cutting off and starting
-- over.
-- With the desktops view open, it draws the switch itself (without the
-- full-screen slide layer). Each chained shortcut finishes the previous one and
-- requests its own.
local function overview_transition(target_id, commit)
  flush_pending()
  local workspace = hl.get_active_workspace()
  if not regular(workspace) or not target_id or target_id < 1 or target_id == workspace.id then
    commit()
    return
  end
  serial = serial + 1
  wait_for_done(serial, commit)
  pending.overview = true
  pending.target = target_id
  hl.dispatch(hl.dsp.event(overview_switch_event .. " " .. serial .. " " .. workspace.id .. " " .. target_id))
end

local function transition(target_id, commit)
  if swipe.active then
    swipe.active = false
    if not swipe.overview then emit("cancel", swipe.token) end
  end
  if overview_visible() then
    overview_transition(target_id, commit)
    return
  end
  if pending and pending.keyboard and target_id and target_id > 0 then
    if target_id ~= pending.target then
      pending.target = target_id
      pending.commit = commit
      fallback_timer:set_enabled(true)
      emit("extend", pending.token, target_id)
    end
    return
  end
  flush_pending()
  local workspace = hl.get_active_workspace()
  if not regular(workspace) or not target_id or target_id < 1 or target_id == workspace.id then
    commit()
    return
  end
  serial = serial + 1
  wait_for_done(serial, commit)
  pending.keyboard = true
  pending.target = target_id
  emit("animate", serial, workspace.id, target_id, border_fields())
end

-- Neighboring open desktop on the active monitor, like Hyprland's m+1 and m-1,
-- which wrap around at the last one.
local function monitor_neighbor(step)
  local monitor = hl.get_active_monitor()
  local current = origin_workspace()
  if not monitor or not regular(current) then return nil end
  local ids = {}
  for _, workspace in ipairs(hl.get_workspaces() or {}) do
    if regular(workspace) and workspace.monitor and workspace.monitor.name == monitor.name then
      table.insert(ids, workspace.id)
    end
  end
  table.sort(ids)
  for index, id in ipairs(ids) do
    if id == current.id then return ids[(index - 1 + step) % #ids + 1] end
  end
  return nil
end

for slot = 1, slots do
  -- The same keys as Omarchy (by keycode, for any keyboard layout). With no
  -- desktop at that number, nothing happens.
  local key = "code:" .. (slot + 9)
  o.rebind("SUPER + " .. key, "Switch to workspace " .. slot, function()
    local target = slot_workspace(hl.get_active_monitor(), slot)
    if target then transition(target, o.workspaces.focus(slot)) end
  end)
  -- Moving a window to a number with no desktop would create it: also nothing.
  local move, move_silently = o.workspaces.move_window(slot), o.workspaces.move_window(slot, false)
  o.rebind("SUPER + SHIFT + " .. key, "Move window to workspace " .. slot, function()
    if slot_workspace(hl.get_active_monitor(), slot) then move() end
  end)
  o.rebind("SUPER + SHIFT + ALT + " .. key, "Move window silently to workspace " .. slot, function()
    if slot_workspace(hl.get_active_monitor(), slot) then move_silently() end
  end)
end

-- With the destination computed, the switch goes to that desktop and not to
-- m+1 or m-1: chained, m+1 would count from the one Hyprland still shows.
local function monitor_neighbor_transition(step, relative)
  local target = monitor_neighbor(step)
  transition(target, target and focus_workspace(target)
    or function() hl.dispatch(hl.dsp.focus({ workspace = relative })) end)
end

o.rebind("SUPER + TAB", "Next workspace", function() monitor_neighbor_transition(1, "m+1") end)
o.rebind("SUPER + SHIFT + TAB", "Previous workspace", function() monitor_neighbor_transition(-1, "m-1") end)
o.rebind("SUPER + CTRL + TAB", "Former workspace", function()
  local monitor = hl.get_active_monitor()
  local last = hl.get_last_workspace and hl.get_last_workspace()
  local same_monitor = regular(last) and monitor and last.monitor and last.monitor.name == monitor.name
  -- The former desktop may be gone (Hyprland deletes an empty one): going
  -- back would create it again.
  if not (same_monitor and exists(last.id)) then return end
  transition(last.id, function()
    hl.dispatch(hl.dsp.focus({ workspace = "previous_per_monitor" }))
  end)
end)

-- Ctrl + Super + arrows, like on Windows: the adjacent existing desktop on
-- the same monitor, without wrapping (on the first or last it does nothing,
-- just like the gesture).
local function adjacent_slot_transition(step)
  local workspace = origin_workspace()
  if not regular(workspace) then return end
  local target = existing_neighbor(workspace.id, step)
  if target then transition(target, o.workspaces.focus(slot_of(target))) end
end

o.rebind("SUPER + CTRL + LEFT", "Previous desktop", function() adjacent_slot_transition(-1) end)
o.rebind("SUPER + CTRL + RIGHT", "Next desktop", function() adjacent_slot_transition(1) end)
-- Omarchy used Ctrl + Super + arrows to move between the windows of a group:
-- that becomes Ctrl + Super + Alt + arrows.
o.bind("SUPER + CTRL + ALT + LEFT", "Move grouped window focus left", hl.dsp.group.prev())
o.bind("SUPER + CTRL + ALT + RIGHT", "Move grouped window focus right", hl.dsp.group.next())

--- Three-finger gesture ------------------------------------------------------

local function swipe_offset() return swipe.travel / swipe_distance end

-- Fingers moving left (negative delta.x) advance to the next desktop.
local function add_swipe_delta(event)
  local delta = event and event.delta
  if not (delta and delta.x) then return end
  local before = swipe_offset()
  swipe.travel = swipe.travel - delta.x
  swipe.vertical_travel = swipe.vertical_travel + (delta.y or 0)
  local time = event.time_ms
  if time and swipe.time and time > swipe.time then
    swipe.velocity = (swipe_offset() - before) / ((time - swipe.time) / 1000)
  end
  swipe.time = time or swipe.time
end

-- Hyprland calls all three with the event only: source stays "swipe".
local function swipe_start(event, source)
  flush_pending()
  local monitor = hl.get_active_monitor()
  local workspace = hl.get_active_workspace()
  swipe.active = regular(workspace) and monitor ~= nil
  if not swipe.active then return end
  swipe.source = source or "swipe"
  -- With the view open the layer is not drawn: on release, the view switches by itself.
  swipe.overview = overview_visible()
  swipe.vertical_travel = 0
  local slot = slot_of(workspace.id)
  serial = serial + 1
  swipe.token = serial
  swipe.travel = 0
  swipe.velocity = 0
  swipe.time = event and event.time_ms
  swipe.start_time = swipe.time
  swipe.previous = existing_neighbor(workspace.id, -1) or 0
  swipe.next = existing_neighbor(workspace.id, 1) or 0
  swipe.previous_slot = swipe.previous ~= 0 and slot_of(swipe.previous) or slot - 1
  swipe.next_slot = swipe.next ~= 0 and slot_of(swipe.next) or slot + 1
  add_swipe_delta(event)
  if swipe.overview then return end
  emit("start", swipe.token, workspace.id, swipe.previous, swipe.next, border_fields())
  emit("update", swipe.token, string.format("%.4f", swipe_offset()))
end

local function swipe_update(event, source)
  if not swipe.active or swipe.source ~= (source or "swipe") then return end
  add_swipe_delta(event)
  if swipe.overview then return end
  emit("update", swipe.token, string.format("%.4f", swipe_offset()))
end

local function swipe_finish(event, source)
  if not swipe.active or swipe.source ~= (source or "swipe") then return end
  swipe.active = false
  if swipe.overview ~= overview_visible() then return end
  local offset = swipe_offset()
  local direction = offset >= 0 and 1 or -1
  local target = direction > 0 and swipe.next or swipe.previous
  local target_slot = direction > 0 and swipe.next_slot or swipe.previous_slot
  local finish_time = (event and event.time_ms) or swipe.time
  local quick = finish_time and swipe.start_time and finish_time - swipe.start_time <= flick_max_duration_ms
  local flicked = math.abs(offset) >= flick_minimum_offset and (swipe.velocity * direction >= flick_speed or quick)
  -- A pinch only counts if it was mostly horizontal: a real pinch must not
  -- switch desktops.
  local sideways = swipe.source ~= "pinch" or math.abs(swipe.vertical_travel) < math.abs(swipe.travel)
  local commit = target ~= 0 and sideways and not (event and event.cancelled)
    and (math.abs(offset) >= commit_ratio or flicked)
  if swipe.overview then
    if commit then overview_transition(target, o.workspaces.focus(target_slot)) end
    return
  end
  if commit then
    wait_for_done(swipe.token, o.workspaces.focus(target_slot))
    pending.target = target
  end
  emit("finish", swipe.token, commit and target or 0)
end

-- Replaces Omarchy's gestures, which switched abruptly on release.
for _, direction in ipairs({ "left", "right" }) do
  hl.gesture({ fingers = 3, direction = direction, action = "unset" })
end
hl.gesture({
  fingers = 3,
  direction = "horizontal",
  action = { start = swipe_start, update = swipe_update, finish = swipe_finish },
})

--- Swipes that libinput took as a pinch ----------------------------------

local pinch_watchdog = hl.timer(function()
  swipe_finish({ cancelled = true }, "pinch")
end, { timeout = pinch_idle_timeout_ms, type = "oneshot" })
pinch_watchdog:set_enabled(false)

_G[workspace_swipe_pinch_function] = function(phase, dx, dy, time_ms, cancelled)
  local event = {
    type = "pinch",
    delta = { x = tonumber(dx) or 0, y = tonumber(dy) or 0 },
    time_ms = tonumber(time_ms),
    cancelled = cancelled == true,
  }
  if phase == "start" then
    -- The service's libinput and Hyprland's classified it differently: if
    -- Hyprland already tracks it as a swipe, that wins and the pinch is
    -- discarded.
    if swipe.active and swipe.source == "swipe" then return end
    swipe_start(event, "pinch")
  elseif phase == "update" then
    swipe_update(event, "pinch")
  elseif phase == "finish" then
    pinch_watchdog:set_enabled(false)
    swipe_finish(event, "pinch")
    return
  else
    return
  end
  -- set_enabled(true) restarts the count from zero.
  if swipe.active and swipe.source == "pinch" then pinch_watchdog:set_enabled(true) end
end

-- No layer animation: it must appear and disappear in the same frame as the
-- real desktop, which it covers exactly.
hl.layer_rule({ match = { namespace = "^" .. swipe_layer_namespace .. "$" }, no_anim = true, animation = "none" })

local function start_pinch_helper() hl.exec_cmd(start_pinch_service) end
hl.on("hyprland.start", start_pinch_helper)
hl.on("config.reloaded", start_pinch_helper)
