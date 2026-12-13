-- Alt + Tab like on Windows, with no animation: the windows of the current
-- desktop in order of use. Alt + Tab once goes to the last window used, and
-- again (after releasing Alt) comes back. Holding Alt, each Tab goes one
-- window further back in time and Shift + Tab one forward; Alt + Shift + Tab
-- alone goes to the window used longest ago. Each window comes to the front
-- at once, and releasing Alt leaves the last one.
--
-- The order is taken when the cycle starts: focusing each window changes
-- Hyprland's history, and following it would bounce between the first two.
local modifier_release = ... or dofile(debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$") .. "/modifier-release.lua")

-- Event the overview (Overview.qml) listens to.
local switcher_event = "omarchy-spaces-switcher"
-- Addresses of the cycle's windows, most recently used first, and the
-- position of the focused one. nil when there is no cycle (Alt released).
local cycle_windows
local cycle_position

local function windows_by_recent_use()
  local workspace = hl.get_active_workspace()
  if not workspace then return {} end
  local windows = {}
  for _, window in ipairs(hl.get_windows({ workspace = tostring(workspace.id), mapped = true }) or {}) do
    if not window.hidden then table.insert(windows, window) end
  end
  table.sort(windows, function(first, second) return first.focus_history_id < second.focus_history_id end)
  local addresses = {}
  for index, window in ipairs(windows) do addresses[index] = window.address end
  return addresses
end

-- direction: 1 goes back in time (Tab) and -1 forward (Shift + Tab).
local function step(direction)
  if not cycle_windows then
    cycle_windows = windows_by_recent_use()
    cycle_position = 1
  end
  local count = #cycle_windows
  if count < 2 then return end
  cycle_position = (cycle_position - 1 + direction) % count + 1
  local address = cycle_windows[cycle_position]
  -- The overview may still be focusing the window picked with a click: it
  -- stops, so it does not undo this selection.
  hl.dispatch(hl.dsp.event(switcher_event .. " focus-elsewhere"))
  hl.dispatch(hl.dsp.focus({ window = "address:" .. address }))
  hl.dispatch(hl.dsp.window.bring_to_top())
end

-- Replace Omarchy's Alt + Tab and Alt + Shift + Tab (next window in layout
-- order). Holding Tab repeats like any key.
o.rebind("ALT + TAB", "Switch to the previously used window", function() step(1) end, { repeating = true })
o.rebind("ALT + SHIFT + TAB", "Switch to the window used longest ago", function() step(-1) end, { repeating = true })

modifier_release.on_release(function(modifier)
  if modifier ~= "ALT" then return end
  cycle_windows = nil
  cycle_position = nil
end)
