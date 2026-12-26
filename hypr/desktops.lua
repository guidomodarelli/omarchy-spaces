-- Add and remove desktops like on a Mac, from the desktops bar of the window
-- switcher (workspace-overview.qml).
--
-- Hyprland deletes an empty desktop as soon as it stops being shown, so an
-- added desktop is marked persistent (a workspace rule) and stays even with no
-- windows. Added desktops are saved to a state file so they come back when
-- Hyprland reloads or on login.
--
-- - Add: an empty desktop after the monitor's last one.
-- - Remove: its windows move to the previous desktop (or the next one, if it
--   was the first) and the desktops above it drop one number, so no gap is
--   left: 4 becomes 3, like on a Mac.
-- - Reorder: a desktop takes another one's place with its windows, and the
--   ones in between shift one place. Numbers follow the new order.
-- - Rename: a custom name instead of "Escritorio N", saved in names_file
--   (id, tab, name), which the QML reads. It follows the desktop when
--   reordering or renumbering, and is deleted when the desktop is removed.
--
-- The QML calls the global functions below with Hyprland.dispatch.

local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$") or "."
-- Which ids belong to each monitor (up to 16 desktops with a single monitor).
local range = dofile(directory .. "/range.lua")
-- Global functions the QML calls.
local add_function = "omarchy_spaces_desktop_add"
local remove_function = "omarchy_spaces_desktop_remove"
local move_function = "omarchy_spaces_desktop_move"
local rename_function = "omarchy_spaces_desktop_rename"
-- Maximum name length, in bytes.
local name_max_bytes = 60
-- Temporary number used when reordering: while the desktops rotate, one waits
-- here for a moment as the others shift one place. Outside every monitor block.
local parking_id = 999
local state_directory = (os.getenv("XDG_STATE_HOME") or ((os.getenv("HOME") or "") .. "/.local/state")) .. "/omarchy-spaces"
local state_file = state_directory .. "/desktops"
local names_file = state_directory .. "/desktop-names"
-- Hyprland deletes the removed desktop a moment later, and until then its
-- number is taken: renumbering waits for it, checking every
-- renumber_interval_ms, up to renumber_attempts times.
local renumber_interval_ms = 20
local renumber_attempts = 50

-- Added desktops (id -> true): persistent even when empty.
local added = {}
-- Custom names (id -> name).
local names = {}
local shift_down_when_gone

local function regular(workspace) return workspace and workspace.id and workspace.id > 0 end

-- A monitor's desktops are identified by the first id of their range.
local function block_of(id) return range.first_of(id) end

local function log_error(message) print("workspace-desktops: " .. message) end

local function load_state()
  local file = io.open(state_file, "r")
  if not file then return end
  for line in file:lines() do
    local id = tonumber(line)
    if id and id > 0 then added[id] = true end
  end
  file:close()
end

local function load_names()
  local file = io.open(names_file, "r")
  if not file then return end
  for line in file:lines() do
    local id, name = line:match("^(%d+)\t(.+)$")
    if id then names[tonumber(id)] = name end
  end
  file:close()
end

local function save_names()
  local ids = {}
  for id in pairs(names) do table.insert(ids, id) end
  table.sort(ids)
  local file = io.open(names_file, "w")
  if not file then
    os.execute("mkdir -p '" .. state_directory:gsub("'", "'\\''") .. "'")
    file = io.open(names_file, "w")
  end
  if not file then
    log_error("could not save " .. names_file)
    return
  end
  for _, id in ipairs(ids) do file:write(id, "\t", names[id], "\n") end
  file:close()
end

-- A single-line name, without extra spaces and no longer than the maximum
-- (without cutting a UTF-8 character in half). Empty means "no name".
local function clean_name(name)
  local text = tostring(name or ""):gsub("%c", " "):gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
  if #text > name_max_bytes then
    text = text:sub(1, name_max_bytes)
    -- Drop trailing continuation bytes and the start of a cut-off character.
    while #text > 0 and text:byte(#text) >= 0x80 and text:byte(#text) < 0xC0 do text = text:sub(1, -2) end
    if #text > 0 and text:byte(#text) >= 0xC0 then text = text:sub(1, -2) end
  end
  return text
end

--- Names a desktop; an empty name goes back to "Escritorio N".
local function rename_desktop(id, name)
  id = tonumber(id)
  if not id or id < 1 then return false end
  local text = clean_name(name)
  names[id] = text ~= "" and text or nil
  save_names()
  return true
end

local function save_state()
  local ids = {}
  for id in pairs(added) do table.insert(ids, id) end
  table.sort(ids)
  local file = io.open(state_file, "w")
  if not file then
    os.execute("mkdir -p '" .. state_directory:gsub("'", "'\\''") .. "'")
    file = io.open(state_file, "w")
  end
  if not file then
    log_error("could not save " .. state_file)
    return
  end
  for _, id in ipairs(ids) do file:write(id, "\n") end
  file:close()
end

local function set_persistent(id, persistent)
  hl.workspace_rule({ workspace = tostring(id), persistent = persistent })
end

-- Desktops (ids) of the monitor's block, in order.
local function block_ids(block)
  local ids, seen = {}, {}
  for _, workspace in ipairs(hl.get_workspaces() or {}) do
    if regular(workspace) and block_of(workspace.id) == block and not seen[workspace.id] then
      seen[workspace.id] = true
      table.insert(ids, workspace.id)
    end
  end
  table.sort(ids)
  return ids
end

local function monitor_named(name)
  if name and name ~= "" and hl.get_monitor then
    local monitor = hl.get_monitor(name)
    if monitor then return monitor end
  end
  return hl.get_active_monitor()
end

local function monitor_block(monitor)
  local workspace = monitor and monitor.active_workspace
  if regular(workspace) then return block_of(workspace.id) end
  return range.first_of_monitor(monitor)
end

--- Adds an empty desktop after the monitor's last one (the active monitor if
--- none is named). Returns its id, or nil if the block is full.
local function add_desktop(monitor_name)
  local monitor = monitor_named(monitor_name)
  local block = monitor_block(monitor)
  local ids = block_ids(block)
  local first, last = block, block + range.capacity() - 1
  local id = (ids[#ids] or first - 1) + 1
  if id > last then
    -- No room at the end: use the block's first gap.
    id = nil
    local taken = {}
    for _, existing in ipairs(ids) do taken[existing] = true end
    for candidate = first, last do
      if not taken[candidate] then
        id = candidate
        break
      end
    end
  end
  if not id then return nil end
  added[id] = true
  save_state()
  if monitor then
    hl.workspace_rule({ workspace = tostring(id), persistent = true, monitor = monitor.name })
  else
    set_persistent(id, true)
  end
  return id
end

-- La vista sigue al escritorio de origen incluso durante una rotación.
-- El cero invalida el origen antes de que otro escritorio reutilice su número.
local desktop_id_event = "omarchy-spaces-desktop-id"
local function notify_id_change(previous, current)
  hl.dispatch(hl.dsp.event(string.format("%s %d %d", desktop_id_event, previous, current)))
end

local function change_id(previous, current)
  hl.dispatch(hl.dsp.workspace.change_id({ workspace = tostring(previous), id = current }))
  if omarchy_spaces_reassign_minimized then omarchy_spaces_reassign_minimized(previous, current) end
  notify_id_change(previous, current)
end

-- Drops the desktops above one number (bottom to top) to fill the removed
-- desktop's gap, along with their persistence. Each new number must be free
-- before the change: that is why persistence moves afterwards, since marking a
-- free number persistent creates that desktop.
local function shift_down(ids)
  for _, old in ipairs(ids) do
    local new = old - 1
    change_id(old, new)
    if added[old] then
      added[old] = nil
      set_persistent(old, false)
      added[new] = true
      set_persistent(new, true)
    end
    names[new], names[old] = names[old], nil
  end
  save_state()
  save_names()
end

local renumber_timer
-- Waits for Hyprland to delete the removed desktop, then drops the ones above.
shift_down_when_gone = function(removed_id, ids)
  if not hl.get_workspace(removed_id) then
    shift_down(ids)
    return
  end
  if renumber_timer then renumber_timer:set_enabled(false) end
  local attempts = 0
  renumber_timer = hl.timer(function()
    attempts = attempts + 1
    if hl.get_workspace(removed_id) and attempts < renumber_attempts then return end
    renumber_timer:set_enabled(false)
    if hl.get_workspace(removed_id) then
      log_error("desktop " .. removed_id .. " was not deleted; the ones above keep their number")
      return
    end
    shift_down(ids)
  end, { timeout = renumber_interval_ms, type = "repeat" })
end

--- Removes a desktop: its windows move to the previous one (or the next) and
--- the ones above it on the same monitor drop one number. It never removes the
--- only desktop.
local function remove_desktop(id)
  id = tonumber(id)
  if not id or id < 1 then return false end
  local block = block_of(id)
  local ids = block_ids(block)
  local index
  for position, existing in ipairs(ids) do
    if existing == id then index = position end
  end
  if not index or #ids < 2 then return false end
  local destination = ids[index - 1] or ids[index + 1]

  -- If it is being shown, first switch to the destination.
  local active = hl.get_active_workspace()
  if regular(active) and active.id == id then
    hl.dispatch(hl.dsp.focus({ workspace = tostring(destination) }))
  end
  for _, window in ipairs(hl.get_workspace_windows(id) or {}) do
    hl.dispatch(hl.dsp.window.move({ workspace = tostring(destination), follow = false, window = "address:" .. window.address }))
  end

  added[id] = nil
  set_persistent(id, false)
  save_state()
  names[id] = nil
  save_names()

  if omarchy_spaces_reassign_minimized then omarchy_spaces_reassign_minimized(id, destination) end
  notify_id_change(id, 0)
  local above = {}
  for position = index + 1, #ids do table.insert(above, ids[position]) end
  if #above > 0 then shift_down_when_gone(id, above) end
  return true
end

--- Number changes to move desktop from_id to to_id's place, shifting the ones
--- in between by one place, within ids (the monitor's, in order). It is a
--- rotation: from_id waits at parking while the others shift, so each new
--- number is already free when used. Empty if there is nothing to move.
local function reorder_plan(ids, from_id, to_id, parking)
  local from_index, to_index
  for index, id in ipairs(ids) do
    if id == from_id then from_index = index end
    if id == to_id then to_index = index end
  end
  if not from_index or not to_index or from_index == to_index then return {} end
  local plan = { { from = from_id, to = parking } }
  local step = from_index < to_index and 1 or -1
  for index = from_index + step, to_index, step do
    table.insert(plan, { from = ids[index], to = ids[index - step] })
  end
  table.insert(plan, { from = parking, to = to_id })
  return plan
end

--- Moves desktop from_id to to_id's place (same monitor), with its windows and
--- its persistence.
local function move_desktop(from_id, to_id)
  from_id, to_id = tonumber(from_id), tonumber(to_id)
  if not from_id or not to_id or block_of(from_id) ~= block_of(to_id) then return false end
  if hl.get_workspace(parking_id) then
    log_error("temporary number " .. parking_id .. " is taken; not reordering")
    return false
  end
  local plan = reorder_plan(block_ids(block_of(from_id)), from_id, to_id, parking_id)
  if #plan == 0 then return false end
  local persistent, moved_names = {}, {}
  for _, rename in ipairs(plan) do
    change_id(rename.from, rename.to)
    persistent[rename.to] = added[rename.from] or persistent[rename.from] or false
    moved_names[rename.to] = names[rename.from] or moved_names[rename.from] or false
  end
  -- Persistence follows each desktop, after the number changes (marking a
  -- free number persistent would create that desktop).
  for _, rename in ipairs(plan) do
    if rename.to ~= parking_id then
      added[rename.to] = persistent[rename.to] or nil
      set_persistent(rename.to, persistent[rename.to] == true)
      names[rename.to] = moved_names[rename.to] or nil
    end
  end
  save_state()
  save_names()
  return true
end

_G[add_function] = add_desktop
_G[remove_function] = remove_desktop
_G[move_function] = move_desktop
_G[rename_function] = rename_desktop

load_state()
load_names()
for id in pairs(added) do set_persistent(id, true) end

return { add = add_desktop, remove = remove_desktop, move = move_desktop, rename = rename_desktop, reorder_plan = reorder_plan }
