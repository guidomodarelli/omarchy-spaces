-- Verifies Alt + Tab like on Windows (hypr/window-cycle.lua): the windows of
-- the current desktop in order of use, the order kept during the cycle and
-- the cycle ending when Alt is released.
-- Run with: lua tests/window_cycle_test.lua
local bindings = {}
local focused = {}
local brought_to_top = 0
local release_listeners = {}
local active_workspace = { id = 3 }
-- Hyprland's windows: focus_history_id 0 is the focused one.
local windows = {}
local window_filters = {}
-- Events sent to the overview (Overview.qml), in order, with the focus they
-- precede: "event" or "focus <address>".
local timeline = {}
-- Layers of the overview returned by hl.get_layers: empty means it is closed.
local overview_layers = {}

local function set_windows(list)
  windows = {}
  for _, window in ipairs(list) do
    table.insert(windows, { address = window[1], focus_history_id = window[2], hidden = window[3] or false })
  end
end

-- Focusing a window moves it to the front of Hyprland's history, as in the
-- real session: the cycle must not follow that new order.
local function focus(address)
  local previous_id
  for _, window in ipairs(windows) do
    if window.address == address then previous_id = window.focus_history_id end
  end
  for _, window in ipairs(windows) do
    if window.address == address then window.focus_history_id = 0
    elseif window.focus_history_id < previous_id then window.focus_history_id = window.focus_history_id + 1 end
  end
  table.insert(focused, address)
end

o = {
  rebind = function(key, _, callback, options) bindings[key] = { callback = callback, options = options } end,
}
hl = {
  get_active_workspace = function() return active_workspace end,
  get_layers = function(filter)
    assert(filter and filter.namespace == "omarchy-spaces-overview", "It must look up only the overview layer")
    return overview_layers
  end,
  get_windows = function(filter)
    table.insert(window_filters, filter)
    local copy = {}
    for _, window in ipairs(windows) do table.insert(copy, window) end
    return copy
  end,
  dispatch = function(dispatcher)
    if dispatcher.event then table.insert(timeline, dispatcher.event) end
    if dispatcher.focus then
      local address = dispatcher.focus:match("^address:(.+)$")
      table.insert(timeline, "focus " .. address)
      focus(address)
    end
    if dispatcher.bring_to_top then brought_to_top = brought_to_top + 1 end
  end,
  dsp = {
    focus = function(options) return { focus = options.window } end,
    event = function(data) return { event = data } end,
    window = { bring_to_top = function() return { bring_to_top = true } end },
  },
}
local modifier_release = { on_release = function(listener) table.insert(release_listeners, listener) end }

loadfile("hypr/window-cycle.lua")(modifier_release)

local function press(key) bindings[key].callback() end
local function release(modifier)
  for _, listener in ipairs(release_listeners) do listener(modifier) end
end
local function last_focused() return focused[#focused] end

-- It replaces Omarchy's Alt + Tab and Alt + Shift + Tab, and holding Tab repeats.
assert(bindings["ALT + TAB"] and bindings["ALT + TAB"].options.repeating, "Alt + Tab must be bound and repeat while held")
for _, keys in ipairs({ "ALT + TAB", "ALT + SHIFT + TAB" }) do
  assert(bindings[keys].options.submap_universal, keys .. " must also work inside the picker submap (Alt + ` held)")
end
assert(bindings["ALT + SHIFT + TAB"] and bindings["ALT + SHIFT + TAB"].options.repeating,
  "Alt + Shift + Tab must be bound and repeat while held")
assert(#release_listeners == 1, "It must listen to the modifier releases")

-- Order of use: a (focused), b, c, d.
set_windows({ { "0xc", 2 }, { "0xa", 0 }, { "0xd", 3 }, { "0xb", 1 } })

-- Alt + Tab once goes to the last one used, and again comes back.
press("ALT + TAB")
assert(last_focused() == "0xb", "Alt + Tab must go to the last window used, got " .. tostring(last_focused()))
assert(brought_to_top == 1, "The window must come to the front")
-- The overview stops any pending focus from a click before the cycle focuses,
-- so it cannot take the focus back.
assert(timeline[1] == "omarchy-spaces-switcher focus-elsewhere" and timeline[2] == "focus 0xb",
  "Alt + Tab must tell the overview to stop its pending focus before focusing: " .. table.concat(timeline, ", "))
assert(window_filters[1].workspace == "3" and window_filters[1].mapped == true, "Only the current desktop's mapped windows count")
release("ALT")
press("ALT + TAB")
assert(last_focused() == "0xa", "A second Alt + Tab must come back to the first window")
release("ALT")

-- Holding Alt, each Tab goes further back in the order taken at the start,
-- not in the history that each focus changes, and wraps around.
press("ALT + TAB")
press("ALT + TAB")
press("ALT + TAB")
assert(last_focused() == "0xd", "Three Tabs must reach the fourth window, got " .. tostring(last_focused()))
press("ALT + TAB")
assert(last_focused() == "0xa", "After the last one it must wrap to the first")
-- Shift + Tab with Alt held goes one window forward.
press("ALT + SHIFT + TAB")
assert(last_focused() == "0xd", "Shift + Tab must go back one window in the same cycle")
release("ALT")

-- Releasing Super does not end the Alt cycle.
set_windows({ { "0xa", 0 }, { "0xb", 1 }, { "0xc", 2 } })
press("ALT + TAB")
release("SUPER")
press("ALT + TAB")
assert(last_focused() == "0xc", "Releasing Super must not end the Alt + Tab cycle, got " .. tostring(last_focused()))
release("ALT")

-- Alt + Shift + Tab alone goes to the window used longest ago.
set_windows({ { "0xa", 0 }, { "0xb", 1 }, { "0xc", 2 } })
press("ALT + SHIFT + TAB")
assert(last_focused() == "0xc", "Alt + Shift + Tab alone must go to the window used longest ago")
release("ALT")

-- Hidden windows are skipped, and with a single window nothing happens.
set_windows({ { "0xa", 0 }, { "0xh", 1, true }, { "0xb", 2 } })
press("ALT + TAB")
assert(last_focused() == "0xb", "Hidden windows must be skipped")
release("ALT")
set_windows({ { "0xa", 0 } })
local focus_count = #focused
press("ALT + TAB")
assert(#focused == focus_count, "With one window Alt + Tab must do nothing")
release("ALT")

-- A window that closes during the cycle is skipped: A, B, C; Alt + Tab goes to
-- B, C closes, and the next Tab goes to A instead of the closed C.
set_windows({ { "0xa", 0 }, { "0xb", 1 }, { "0xc", 2 } })
press("ALT + TAB")
assert(last_focused() == "0xb")
for index = #windows, 1, -1 do
  if windows[index].address == "0xc" then table.remove(windows, index) end
end
press("ALT + TAB")
assert(last_focused() == "0xa", "A window closed during the cycle must be skipped, got " .. tostring(last_focused()))
release("ALT")

-- With the overview open (Super + Tab left it open) it holds the keyboard:
-- Alt + Tab asks it to close and focus the window, and does not focus itself.
set_windows({ { "0xa", 0 }, { "0xb", 1 } })
overview_layers = { { namespace = "omarchy-spaces-overview", mapped = true } }
local focus_before = #focused
press("ALT + TAB")
assert(#focused == focus_before, "With the overview open, Alt + Tab must not focus directly")
assert(timeline[#timeline] == "omarchy-spaces-switcher focus-elsewhere 0xb",
  "With the overview open, Alt + Tab must send the window to the overview: " .. tostring(timeline[#timeline]))
release("ALT")
overview_layers = {}

print("Alt + Tab in order of use verified: back and forth, cycle while holding Alt, Shift + Tab, hidden windows and a single window.")
