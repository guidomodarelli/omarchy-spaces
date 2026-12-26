-- Checks the Mac-style desktop switch (workspace-swipe.lua): which desktop
-- each shortcut and the gesture picks, that the real switch waits for the QML
-- to finish sliding (or for the fallback timeout), and that the gesture only
-- switches desktops if it passed halfway or was fast.
local gestures, bindings, events, focused, layer_rules = {}, {}, {}, {}, {}
-- timer is the switch fallback (the first one created); timers holds all of them.
local timer
local timers = {}
local active_workspace = { id = 2, monitor = { name = "HDMI-A-1" } }
local monitor = { name = "HDMI-A-1" }
local last_workspace = { id = 1, monitor = { name = "HDMI-A-1" } }
local workspaces
-- Sets which desktops exist (plus a special one, which never counts).
local function set_desktops(ids)
  workspaces = { { id = -98, monitor = monitor } }
  for _, id in ipairs(ids) do table.insert(workspaces, { id = id, monitor = monitor }) end
end
local function desktops_up_to(last)
  local ids = {}
  for id = 1, last do table.insert(ids, id) end
  return ids
end
set_desktops(desktops_up_to(5))
local moved = {}

-- Stand-in for hl.timer: stores the callback to fire it by hand. Like in
-- Hyprland, a oneshot timer fires only once in its life (enabling it again
-- does nothing) and a repeat timer stays enabled until its callback disables it.
local function new_timer(callback, options)
  local created = { callback = callback, type = options.type, timeout = options.timeout, enabled = true, restarts = 0 }
  function created:set_enabled(enabled)
    if enabled then self.restarts = self.restarts + 1 end
    self.enabled = enabled
  end
  function created:fire()
    assert(self.enabled, "A timer must not fire while disabled")
    assert(not self.expired, "A oneshot timer that already fired never fires again in Hyprland")
    if self.type == "oneshot" then
      self.enabled = false
      self.expired = true
    end
    self.callback()
  end
  table.insert(timers, created)
  timer = timer or created
  return created
end

-- Omarchy's per-monitor desktops, with a single monitor in block 0.
o = {
  rebind = function(keys, _, callback) bindings[keys] = callback end,
  bind = function(keys, _, dispatcher) bindings[keys] = dispatcher end,
  workspaces = {
    slots = 10,
    workspace_id = function(_, slot) return slot end,
    focus = function(slot) return function() table.insert(focused, "slot " .. slot) end end,
    move_window = function(slot, follow)
      return function() table.insert(moved, "slot " .. slot .. (follow == false and " silently" or "")) end
    end,
  },
}
local handlers, commands = {}, {}
hl = {
  on = function(name, handler) handlers[name] = handler end,
  exec_cmd = function(command) table.insert(commands, command) end,
  timer = new_timer,
  gesture = function(gesture) table.insert(gestures, gesture) end,
  layer_rule = function(rule) table.insert(layer_rules, rule) end,
  get_active_workspace = function() return active_workspace end,
  get_active_monitor = function() return monitor end,
  get_workspaces = function() return workspaces end,
  get_last_workspace = function() return last_workspace end,
  get_config = function(option)
    if option == "general.border_size" then return 2 end
    return { colors = { option == "general.col.active_border" and "0xff81a1c1" or "0xaa595959" } }
  end,
  dispatch = function(dispatcher)
    if dispatcher.event then table.insert(events, dispatcher.event) return end
    table.insert(focused, "workspace " .. dispatcher.focus.workspace)
  end,
  dsp = {
    event = function(data) return { event = data } end,
    focus = function(target) return { focus = target } end,
    group = {
      prev = function() return { group = "prev" } end,
      next = function() return { group = "next" } end,
    },
  },
}

dofile("hypr/slide.lua")

local function last_event()
  local fields = {}
  for field in events[#events]:gmatch("%S+") do table.insert(fields, field) end
  assert(table.remove(fields, 1) == "omarchy-spaces-slide", "Event with unexpected name: " .. events[#events])
  return fields
end

local function done(token) _G.omarchy_spaces_slide_done(token) end

assert(timer and timer.type == "repeat" and not timer.enabled, "The fallback must start disabled")
assert(#layer_rules == 1 and layer_rules[1].no_anim, "The layer must have no animation of its own")

-- Super + 3: slides from 2 to 3 and only switches desktops once the QML reports.
bindings["SUPER + code:12"]()
local fields = last_event()
assert(fields[1] == "animate" and fields[3] == "2" and fields[4] == "3", "Super + 3 must slide from desktop 2 to 3")
assert(fields[5] == "#ff81a1c1" and fields[6] == "#aa595959" and fields[7] == "2", "It must pass the border colors and width")
assert(#focused == 0 and timer.enabled, "The switch must wait for the QML, with the fallback running")
done(fields[2])
assert(focused[1] == "slot 3" and not timer.enabled, "When done it must switch with Omarchy's shortcut")

-- An old or repeated notice changes nothing.
done(fields[2])
assert(#focused == 1, "A repeated notice must not switch desktops again")

-- If the QML does not report, the fallback switches anyway.
bindings["SUPER + code:10"]()
timer:fire()
assert(focused[2] == "slot 1" and not timer.enabled, "Without a QML notice, the fallback must switch desktops")

-- The fallback keeps working after it fired once: otherwise a second lost
-- notice leaves the switch pending forever and every shortcut stops working.
active_workspace = { id = 1, monitor = monitor }
bindings["SUPER + code:11"]()
timer:fire()
assert(focused[3] == "slot 2" and not timer.enabled, "The fallback must switch again after having fired before")
active_workspace = { id = 2, monitor = monitor }

-- To the current desktop, it switches immediately (no slide).
local event_count = #events
bindings["SUPER + code:11"]()
assert(#events == event_count and focused[4] == "slot 2", "Going to the current desktop must not slide")

-- A new shortcut while another is sliding keeps going on the same strip,
-- without switching desktops midway.
bindings["SUPER + code:13"]()
local chain_token = last_event()[2]
local chain_focused = #focused
bindings["SUPER + code:14"]()
fields = last_event()
assert(fields[1] == "extend" and fields[2] == chain_token and fields[3] == "5", "It must extend the strip to the new destination")
assert(#focused == chain_focused, "It must not switch desktops midway")
-- Quick back and forth: each shortcut redirects the same strip.
bindings["SUPER + code:13"]()
fields = last_event()
assert(fields[1] == "extend" and fields[3] == "4", "Going back must redirect the same strip")
event_count = #events
bindings["SUPER + code:13"]()
assert(#events == event_count, "Repeating the same destination must emit nothing")
done(chain_token)
assert(#focused == chain_focused + 1 and focused[#focused] == "slot 4", "When done it must switch only once, to the last destination")

-- Super + Tab and Super + Shift + Tab belong to the window switcher.
assert(not bindings["SUPER + TAB"] and not bindings["SUPER + SHIFT + TAB"],
  "Super + Tab and Super + Shift + Tab must be left to the window switcher")
set_desktops({ 1, 2, 5 })
active_workspace = { id = 5, monitor = monitor }
bindings["SUPER + CTRL + TAB"]()
fields = last_event()
assert(fields[4] == "1", "Super + Ctrl + Tab must slide to the former desktop")
done(fields[2])
assert(focused[#focused] == "workspace previous_per_monitor", "Super + Ctrl + Tab must switch like Omarchy")

-- Super + number toward a number with no desktop does nothing: it would
-- create it, and like on a Mac only existing desktops are reached.
active_workspace = { id = 2, monitor = monitor }
local missing_events, missing_focused = #events, #focused
bindings["SUPER + code:12"]()
bindings["SUPER + code:19"]()
assert(#events == missing_events and #focused == missing_focused, "Super + 3 and Super + 0 must do nothing without desktops 3 and 10")
-- Nor does moving a window there, which would also create it.
bindings["SUPER + SHIFT + code:12"]()
bindings["SUPER + SHIFT + ALT + code:12"]()
assert(#moved == 0, "Moving a window to a desktop that does not exist must do nothing")
bindings["SUPER + SHIFT + code:14"]()
bindings["SUPER + SHIFT + ALT + code:10"]()
assert(moved[1] == "slot 5" and moved[2] == "slot 1 silently", "Moving a window to an existing desktop works as in Omarchy")
-- Ctrl + Super + arrows skip the gap to the next existing desktop.
bindings["SUPER + CTRL + RIGHT"]()
fields = last_event()
assert(fields[1] == "animate" and fields[4] == "5", "Ctrl + Super + right must skip the missing 3 and 4 and go to 5")
done(fields[2])
assert(focused[#focused] == "slot 5", "It must switch to desktop 5")
active_workspace = { id = 5, monitor = monitor }
missing_events, missing_focused = #events, #focused
bindings["SUPER + CTRL + RIGHT"]()
assert(#events == missing_events and #focused == missing_focused, "After the last existing desktop, Ctrl + Super + right must do nothing")
-- Super + Ctrl + Tab does not bring back a former desktop that is gone.
last_workspace = { id = 4, monitor = monitor }
bindings["SUPER + CTRL + TAB"]()
assert(#events == missing_events and #focused == missing_focused, "Super + Ctrl + Tab must do nothing if the former desktop is gone")
last_workspace = { id = 1, monitor = monitor }

-- Ctrl + Super + arrows: adjacent desktop, without wrapping.
set_desktops(desktops_up_to(16))
active_workspace = { id = 2, monitor = monitor }
bindings["SUPER + CTRL + RIGHT"]()
fields = last_event()
assert(fields[1] == "animate" and fields[3] == "2" and fields[4] == "3", "Ctrl + Super + right must slide to the next one")
done(fields[2])
assert(focused[#focused] == "slot 3", "Ctrl + Super + right must switch with Omarchy's shortcut")
bindings["SUPER + CTRL + LEFT"]()
fields = last_event()
assert(fields[4] == "1", "Ctrl + Super + left must slide to the previous one")
done(fields[2])
active_workspace = { id = 1, monitor = monitor }
local edge_events, edge_focused = #events, #focused
bindings["SUPER + CTRL + LEFT"]()
assert(#events == edge_events and #focused == edge_focused, "On the first desktop, Ctrl + Super + left must do nothing")
active_workspace = { id = 16, monitor = monitor }
bindings["SUPER + CTRL + RIGHT"]()
assert(#events == edge_events and #focused == edge_focused, "On the last desktop, Ctrl + Super + right must do nothing")
-- With a single monitor there are up to 16 desktops: the tenth is not the last.
active_workspace = { id = 10, monitor = monitor }
bindings["SUPER + CTRL + RIGHT"]()
fields = last_event()
assert(fields[1] == "animate" and fields[4] == "11", "With a single monitor, Ctrl + Super + right must go from the tenth to the eleventh")
done(fields[2])
assert(focused[#focused] == "slot 11", "The eleventh desktop is switched to with Omarchy's shortcut")
edge_events, edge_focused = #events, #focused
-- Two quick arrows: the second counts from the destination in progress
-- (Hyprland still shows the starting one) and keeps going, it is not lost.
active_workspace = { id = 2, monitor = monitor }
bindings["SUPER + CTRL + RIGHT"]()
local arrow_token = last_event()[2]
bindings["SUPER + CTRL + RIGHT"]()
fields = last_event()
assert(fields[1] == "extend" and fields[3] == "4", "The second quick arrow must continue to desktop 4")
bindings["SUPER + CTRL + LEFT"]()
bindings["SUPER + CTRL + LEFT"]()
bindings["SUPER + CTRL + LEFT"]()
fields = last_event()
assert(fields[1] == "extend" and fields[3] == "1", "Three left arrows must go back to desktop 1")
done(arrow_token)
assert(focused[#focused] == "slot 1", "When done it must switch to the last destination")
-- Grouped windows move to Ctrl + Super + Alt + arrows.
assert(bindings["SUPER + CTRL + ALT + LEFT"].group == "prev" and bindings["SUPER + CTRL + ALT + RIGHT"].group == "next",
  "Moving between grouped windows must move to Ctrl + Super + Alt + arrows")

-- Gesture: Omarchy's are replaced by a horizontal one that follows the finger.
local unset, swipe = {}, nil
for _, gesture in ipairs(gestures) do
  assert(gesture.fingers == 3, "The desktop gestures are three-finger")
  if gesture.action == "unset" then unset[gesture.direction] = true else swipe = gesture end
end
assert(unset.left and unset.right and swipe.direction == "horizontal" and type(swipe.action) == "table",
  "It must replace Omarchy's gestures with a horizontal one with callbacks")

-- Fingers to the left (negative delta.x): advances to the next one, like on a Mac.
set_desktops(desktops_up_to(16))
active_workspace = { id = 2, monitor = monitor }
local before = #focused
swipe.action.start({ delta = { x = -30, y = 0 }, time_ms = 1000 })
fields = last_event()
assert(fields[1] == "update" and math.abs(tonumber(fields[3]) - 0.1) < 1e-6, "Fingers moving left must advance")
local start_fields = {}
for field in events[#events - 1]:gmatch("%S+") do table.insert(start_fields, field) end
assert(start_fields[2] == "start" and start_fields[4] == "2" and start_fields[5] == "1" and start_fields[6] == "3",
  "The start must report the current desktop and its neighbors (1 and 3)")
swipe.action.update({ delta = { x = -150, y = 0 }, time_ms = 2000 })
swipe.action.finish({ cancelled = false })
fields = last_event()
assert(fields[1] == "finish" and fields[3] == "3", "Past halfway it must confirm the next one")
done(fields[2])
assert(focused[#focused] == "slot 3" and #focused == before + 1, "It must switch to the next one when done")

-- Less than halfway and slow: it snaps back without switching.
before = #focused
swipe.action.start({ delta = { x = 30, y = 0 }, time_ms = 1000 })
swipe.action.update({ delta = { x = 30, y = 0 }, time_ms = 2000 })
swipe.action.finish({ cancelled = false })
fields = last_event()
assert(fields[1] == "finish" and fields[3] == "0" and #focused == before and not timer.enabled, "Without passing halfway it must not switch")

-- A short but fast movement does switch, to the previous one.
swipe.action.start({ delta = { x = 10, y = 0 }, time_ms = 1000 })
swipe.action.update({ delta = { x = 60, y = 0 }, time_ms = 1050 })
swipe.action.finish({ cancelled = false })
fields = last_event()
assert(fields[3] == "1", "A fast movement must confirm the previous one")
done(fields[2])

-- A finger flick that libinput delivers at once (all packets with the same
-- timestamp, no measurable speed) and barely moved: it still switches.
active_workspace = { id = 2, monitor = monitor }
swipe.action.start({ delta = { x = -24, y = 0 }, time_ms = 5000 })
swipe.action.update({ delta = { x = 0, y = 0 }, time_ms = 5000 })
swipe.action.finish({ cancelled = false })
fields = last_event()
assert(fields[3] == "3", "A short finger flick must confirm the next one even if no speed is measured")
done(fields[2])

-- The same travel, but slow and with no speed on release, snaps back.
before = #focused
swipe.action.start({ delta = { x = -24, y = 0 }, time_ms = 6000 })
swipe.action.update({ delta = { x = 0, y = 0 }, time_ms = 6400 })
swipe.action.finish({ cancelled = false })
fields = last_event()
assert(fields[3] == "0" and #focused == before, "A short, slow travel must not switch desktops")

-- The first desktop has no previous one: it does not switch even past halfway.
active_workspace = { id = 1, monitor = monitor }
before = #focused
swipe.action.start({ delta = { x = 200, y = 0 }, time_ms = 1000 })
swipe.action.finish({ cancelled = false })
fields = last_event()
assert(fields[3] == "0" and #focused == before, "With no desktop on that side it must not switch")

-- The swipe skips a gap too, and past the last existing desktop there is none:
-- with 1, 2 and 5, from 2 the next one is 5, and from 5 there is no next.
set_desktops({ 1, 2, 5 })
active_workspace = { id = 2, monitor = monitor }
swipe.action.start({ delta = { x = -30, y = 0 }, time_ms = 3000 })
swipe.action.update({ delta = { x = -150, y = 0 }, time_ms = 4000 })
swipe.action.finish({ cancelled = false })
fields = last_event()
assert(fields[3] == "5", "Swiping must skip the missing 3 and 4 and confirm desktop 5")
done(fields[2])
assert(focused[#focused] == "slot 5", "It must switch to desktop 5")
active_workspace = { id = 5, monitor = monitor }
before = #focused
swipe.action.start({ delta = { x = -250, y = 0 }, time_ms = 7000 })
swipe.action.finish({ cancelled = false })
fields = last_event()
assert(fields[3] == "0" and #focused == before, "Past the last existing desktop a swipe must not create a new one")
set_desktops(desktops_up_to(16))

-- A cancelled gesture does not switch.
active_workspace = { id = 2, monitor = monitor }
swipe.action.start({ delta = { x = -250, y = 0 }, time_ms = 1000 })
swipe.action.finish({ cancelled = true })
fields = last_event()
assert(fields[3] == "0" and #focused == before, "A cancelled gesture must not switch desktops")

-- The slide lives in the shell plugin: the Lua only launches, on start and on
-- reload, the optional touchpad helper, with flock.
assert(#commands == 0, "It must not launch processes before starting: " .. table.concat(commands, " | "))
assert(handlers["hyprland.start"] and handlers["config.reloaded"] == handlers["hyprland.start"],
  "It must start the helper when Hyprland starts and when the config reloads")
handlers["hyprland.start"]()
assert(#commands == 1 and commands[1]:find("omarchy-spaces-slide-pinch.lock", 1, true)
  and commands[1]:find("python3 %-I '[^']*/extras/touchpad%-pinch/workspace_swipe_pinch%.py'$"),
  "It must launch the touchpad helper with flock: " .. table.concat(commands, " | "))

--- Pinch: swipes that libinput mistook, sent by the service ----------------

local pinch_call = _G.omarchy_spaces_slide_pinch
assert(type(pinch_call) == "function", "It must expose the pinch service's global function")
local watchdog = timers[2]
assert(watchdog and watchdog.type == "repeat" and watchdog.timeout == 1000 and not watchdog.enabled,
  "The pinch watchdog must be 1 s and start disabled")

-- Horizontal pinch (fingers to the right, as in the real test): goes back to
-- the previous desktop.
active_workspace = { id = 3, monitor = monitor }
before = #focused
pinch_call("start", 40, 5, 9000, false)
fields = last_event()
local start_fields = {}
for field in events[#events - 1]:gmatch("%S+") do table.insert(start_fields, field) end
assert(start_fields[2] == "start" and start_fields[4] == "3", "The pinch must start the strip from the current desktop")
assert(watchdog.enabled, "The watchdog must run while the pinch lasts")
local restarts = watchdog.restarts
pinch_call("update", 140, 10, 9040, false)
assert(watchdog.restarts == restarts + 1, "Each pinch update must restart the watchdog")
pinch_call("finish", 0, 0, 9060, false)
assert(not watchdog.enabled, "When the pinch ends the watchdog turns off")
fields = last_event()
assert(fields[1] == "finish" and fields[3] == "2", "A horizontal pinch must switch to the previous desktop")
done(fields[2])
assert(#focused == before + 1 and focused[#focused] == "slot 2", "It must switch to the previous desktop")

-- Pinch toward the other side: next.
active_workspace = { id = 3, monitor = monitor }
pinch_call("start", -60, 3, 9500, false)
pinch_call("update", -200, -6, 9550, false)
pinch_call("finish", 0, 0, 9570, false)
fields = last_event()
assert(fields[3] == "4", "A pinch with fingers to the left must go to the next one")
done(fields[2])

-- A real pinch (mostly vertical) does not switch desktops.
active_workspace = { id = 3, monitor = monitor }
before = #focused
pinch_call("start", 20, 80, 10000, false)
pinch_call("update", 10, 120, 10040, false)
pinch_call("finish", 0, 0, 10060, false)
fields = last_event()
assert(fields[3] == "0" and #focused == before, "A vertical pinch must not switch desktops")

-- A pinch cancelled by libinput does not switch.
pinch_call("start", 100, 0, 11000, false)
pinch_call("update", 200, 0, 11040, false)
pinch_call("finish", 0, 0, 11060, true)
fields = last_event()
assert(fields[3] == "0" and #focused == before, "A cancelled pinch must not switch desktops")

-- Arbitration: if Hyprland already tracks the gesture as a swipe, the
-- service's pinch (the same gesture, classified differently) is discarded and
-- does not touch it.
active_workspace = { id = 3, monitor = monitor }
swipe.action.start({ delta = { x = -30, y = 0 }, time_ms = 12000 })
local swipe_token = last_event()[2]
local events_before_pinch = #events
pinch_call("start", 200, 0, 12001, false)
pinch_call("update", 200, 0, 12010, false)
pinch_call("finish", 0, 0, 12020, false)
assert(#events == events_before_pinch, "With a Hyprland swipe in progress, the pinch must emit nothing")
assert(not watchdog.enabled, "A discarded pinch must not leave the watchdog running")
swipe.action.update({ delta = { x = -150, y = 0 }, time_ms = 12100 })
swipe.action.finish({ cancelled = false, time_ms = 12120 })
fields = last_event()
assert(fields[1] == "finish" and fields[2] == swipe_token and fields[3] == "4", "The Hyprland swipe must finish normally")
done(fields[2])

-- And the other way around: a Hyprland swipe that arrives in the middle of a
-- pinch replaces it, and the pinch's late finish is ignored.
active_workspace = { id = 3, monitor = monitor }
pinch_call("start", 30, 0, 13000, false)
swipe.action.start({ delta = { x = -30, y = 0 }, time_ms = 13010 })
local takeover_token = last_event()[2]
events_before_pinch = #events
pinch_call("update", 300, 0, 13020, false)
pinch_call("finish", 0, 0, 13030, false)
assert(#events == events_before_pinch, "The replaced pinch must emit nothing more")
swipe.action.update({ delta = { x = -150, y = 0 }, time_ms = 13100 })
swipe.action.finish({ cancelled = false, time_ms = 13120 })
fields = last_event()
assert(fields[2] == takeover_token and fields[3] == "4", "The Hyprland swipe must win")
done(fields[2])

-- If the service stops sending the pinch midway, the watchdog cancels it and
-- the layer goes away.
active_workspace = { id = 3, monitor = monitor }
before = #focused
pinch_call("start", 200, 0, 14000, false)
pinch_call("update", 200, 0, 14040, false)
watchdog:fire()
fields = last_event()
assert(fields[1] == "finish" and fields[3] == "0" and #focused == before, "The watchdog must cancel the abandoned pinch")
events_before_pinch = #events
pinch_call("finish", 0, 0, 14900, false)
assert(#events == events_before_pinch, "A late finish after the watchdog must emit nothing")

-- Unknown phases, finishes without a start and odd arguments break nothing.
events_before_pinch = #events
pinch_call("bogus", 1, 2, 3, false)
pinch_call("update", 10, 0, 15000, false)
pinch_call("finish", 0, 0, 15010, false)
assert(#events == events_before_pinch, "With no pinch in progress it must emit nothing")
pinch_call("start", "not-a-number", nil, nil, nil)
pinch_call("finish", 0, 0, nil, false)
fields = last_event()
assert(fields[1] == "finish" and fields[3] == "0", "Invalid arguments must be treated as zero movement")

-- With the desktops view open, it draws the switch itself: the shortcuts and
-- the gesture send it their own event and not the slide layer.
local function last_overview_event()
  local event_fields = {}
  for field in events[#events]:gmatch("%S+") do table.insert(event_fields, field) end
  assert(table.remove(event_fields, 1) == "omarchy-spaces-overview-switch",
    "With the view open it must notify the view: " .. events[#events])
  return event_fields
end
_G.omarchy_spaces_overview_visible = true
active_workspace = { id = 2, monitor = monitor }
before = #focused
bindings["SUPER + CTRL + RIGHT"]()
fields = last_overview_event()
assert(fields[2] == "2" and fields[3] == "3", "Ctrl + Super + right must ask the view to go from 2 to 3")
assert(#focused == before, "The switch must wait for the view to have the snapshot ready")
done(fields[1])
assert(focused[#focused] == "slot 3", "When the view reports, it must switch to the next one")
-- Two quick arrows: the second finishes the first and counts from its destination.
bindings["SUPER + CTRL + RIGHT"]()
local first = last_overview_event()
bindings["SUPER + CTRL + RIGHT"]()
fields = last_overview_event()
assert(focused[#focused] == "slot 3" and fields[3] == "4", "The second arrow must count from the first one's destination")
assert(first[1] ~= fields[1], "Each switch carries its own token")
done(fields[1])
assert(focused[#focused] == "slot 4", "It must end on 4")
-- Without a notice from the view, the fallback switches anyway.
active_workspace = { id = 4, monitor = monitor }
bindings["SUPER + CTRL + LEFT"]()
timer:fire()
assert(focused[#focused] == "slot 3", "Without a notice from the view, the fallback must switch")
-- The sideways gesture does not draw the layer and, on release past halfway,
-- asks the view for the switch.
active_workspace = { id = 2, monitor = monitor }
local events_before = #events
swipe.action.start({ delta = { x = -30, y = 0 }, time_ms = 50000 })
swipe.action.update({ delta = { x = -150, y = 0 }, time_ms = 51000 })
assert(#events == events_before, "With the view open the gesture must not draw the layer")
swipe.action.finish({ cancelled = false })
fields = last_overview_event()
assert(fields[3] == "3", "The gesture must ask the view to go to the next one")
done(fields[1])
assert(focused[#focused] == "slot 3", "The gesture must switch to the next one")
_G.omarchy_spaces_overview_visible = false

-- Una liberación tardía no reemplaza la orden que interrumpió el gesto.
active_workspace = { id = 2, monitor = monitor }
swipe.action.start({ delta = { x = -220, y = 0 }, time_ms = 52000 })
_G.omarchy_spaces_overview_visible = true
events_before = #events
swipe.action.finish({ cancelled = false })
assert(#events == events_before and not timer.enabled, "La grilla ya tomó el control del gesto horizontal")
_G.omarchy_spaces_overview_visible = false

swipe.action.start({ delta = { x = -220, y = 0 }, time_ms = 53000 })
bindings["SUPER + CTRL + LEFT"]()
local newer_switch = last_event()
events_before = #events
swipe.action.finish({ cancelled = false })
assert(#events == events_before, "La liberación vieja no puede reemplazar al atajo")
done(newer_switch[2])
assert(focused[#focused] == "slot 1", "El atajo debe conservar el destino elegido")

-- Un gesto ya confirmado cuenta como origen aunque la captura no haya llegado.
active_workspace = { id = 1, monitor = monitor }
swipe.action.start({ delta = { x = -220, y = 0 }, time_ms = 54000 })
swipe.action.finish({ cancelled = false })
bindings["SUPER + CTRL + RIGHT"]()
fields = last_event()
assert(fields[1] == "animate" and fields[4] == "3", "El atajo debe avanzar desde el destino confirmado del gesto")
done(fields[2])
assert(focused[#focused] == "slot 3", "El cambio encadenado debe terminar en el tercer escritorio")

-- Early switch: once the layer has captured the screen it asks Lua to switch
-- under the strip, so the bar follows each destination while it slides. Each
-- destination switches once, and the end of the slide does not switch again.
active_workspace = { id = 1, monitor = monitor }
bindings["SUPER + CTRL + RIGHT"]()
fields = last_event()
local early_token = fields[2]
local early_focused = #focused
_G.omarchy_spaces_slide_commit(early_token, 2)
assert(#focused == early_focused + 1 and focused[#focused] == "slot 2", "The early request must switch to the destination right away")
_G.omarchy_spaces_slide_commit(early_token, 2)
assert(#focused == early_focused + 1, "A repeated early request must not switch again")
_G.omarchy_spaces_slide_commit(early_token, 5)
assert(#focused == early_focused + 1, "An early request for another desktop than the destination must be ignored")
active_workspace = { id = 2, monitor = monitor }
bindings["SUPER + CTRL + RIGHT"]()
assert(last_event()[1] == "extend", "A chained arrow must extend the strip")
_G.omarchy_spaces_slide_commit(early_token, 3)
assert(#focused == early_focused + 2 and focused[#focused] == "slot 3", "Each chained destination switches early too")
done(early_token)
assert(#focused == early_focused + 2, "The end of the slide must not switch again to a destination already shown")
_G.omarchy_spaces_slide_commit(early_token, 3)
assert(#focused == early_focused + 2, "An early request after the end must be ignored")

active_workspace = { id = 1, monitor = monitor }
bindings["SUPER + CTRL + RIGHT"]()
local interrupted_token = last_event()[2]
local before_interrupt = #focused
omarchy_spaces_finish_slide()
assert(last_event()[1] == "cancel" and #focused == before_interrupt + 1 and focused[#focused] == "slot 2")
done(interrupted_token)
assert(#focused == before_interrupt + 1, "Una respuesta tardía no debe repetir el cambio")

swipe.action.start({ delta = { x = -210, y = 0 }, time_ms = 55000 })
local menu_token = last_event()[2]
done(menu_token)
swipe.action.finish({ cancelled = false, time_ms = 55250 })
assert(not timer.enabled and #focused == before_interrupt + 1, "Inicio debe cancelar el gesto sin confirmar")
swipe.action.start({ delta = { x = -210, y = 0 }, time_ms = 56000 })
done(menu_token)
swipe.action.finish({ cancelled = false, time_ms = 56250 })
assert(timer.enabled, "La respuesta anterior canceló un gesto nuevo")
done(last_event()[2])
assert(#focused == before_interrupt + 2 and focused[#focused] == "slot 2")

print("Mac-style desktop switch verified: shortcuts, gesture, pinch, confirmation, fallback and desktops view.")
