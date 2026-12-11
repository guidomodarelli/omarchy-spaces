-- Which desktop ids belong to a monitor, shared by desktops.lua and slide.lua.
--
-- Omarchy gives every monitor a block of ten ids (the first 1-10, the next
-- 11-20; default/hypr/monitor-workspaces.lua). Like a Mac, the plugin allows up
-- to max_desktops desktops: with a single monitor its range runs past its block
-- into the next one, which no other monitor uses. With several monitors each
-- keeps Omarchy's ten, since the next block belongs to another monitor; if one
-- is plugged in later, Omarchy moves the desktops of its block onto it.

local M = {}

M.max_desktops = 16
M.slots = (o.workspaces and o.workspaces.slots) or 10

local function regular(workspace) return workspace and workspace.id and workspace.id > 0 end

local function monitor_count()
  if not hl.get_monitors then return 1 end
  local count = 0
  for _, monitor in ipairs(hl.get_monitors() or {}) do
    if not monitor.is_mirror then count = count + 1 end
  end
  return math.max(count, 1)
end

--- Desktops a monitor can have: max_desktops alone, Omarchy's slots otherwise.
function M.capacity()
  return monitor_count() == 1 and math.max(M.max_desktops, M.slots) or M.slots
end

local function block_first(id) return (id - 1) // M.slots * M.slots + 1 end

--- First id of a monitor's range.
function M.first_of_monitor(monitor)
  if monitor and o.workspaces and o.workspaces.workspace_id then
    return o.workspaces.workspace_id(monitor, 1)
  end
  local workspace = monitor and monitor.active_workspace
  if not regular(workspace) then workspace = hl.get_active_workspace() end
  return regular(workspace) and block_first(workspace.id) or 1
end

--- First id of the range that holds id: the range of the monitor whose
--- desktops can reach it, or its Omarchy block.
function M.first_of(id)
  local capacity = M.capacity()
  if capacity > M.slots then
    local monitors = hl.get_monitors and hl.get_monitors() or { hl.get_active_monitor and hl.get_active_monitor() }
    for _, monitor in ipairs(monitors or {}) do
      if not monitor.is_mirror then
        local first = M.first_of_monitor(monitor)
        if id >= first and id < first + capacity then return first end
      end
    end
  end
  return block_first(id)
end

--- First and last id of the range that holds id.
function M.bounds(id)
  local first = M.first_of(id)
  return first, first + M.capacity() - 1
end

return M
