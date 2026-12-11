-- Checks adding and removing desktops like on a Mac (hypr/desktops.lua):
-- where a new one goes, that it stays persistent and saved, and that when one
-- is removed its windows move to the previous one and the ones above drop one
-- number.
-- Run from the repo root: lua tests/desktops_test.lua

local state_home = os.tmpname()
os.remove(state_home)
local real_getenv = os.getenv
os.getenv = function(name)
  if name == "XDG_STATE_HOME" then return state_home end
  return real_getenv(name)
end

local monitor = { name = "HDMI-A-1" }
-- Connected monitors: one by default; the tests with several add a second.
local monitors = { monitor }
-- Hyprland desktops (id -> windows) and the active one.
local workspaces, active_id
local rules, dispatched
-- Persistent desktops (id -> true) and timers created by the module.
local persistent, timers = {}, {}

local function reset(ids, active)
  workspaces = {}
  for id, windows in pairs(ids) do workspaces[id] = windows end
  active_id = active
  rules, dispatched, timers = {}, {}, {}
end

-- Like Hyprland, deletes an empty, non-persistent desktop that is not shown,
-- but a moment later rather than immediately: until then its number is taken.
local function tick()
  for id, windows in pairs(workspaces) do
    if #windows == 0 and not persistent[id] and id ~= active_id then workspaces[id] = nil end
  end
  for _, timer in ipairs(timers) do
    if timer.enabled then timer.callback() end
  end
end

local function workspace_list()
  local list = {}
  for id in pairs(workspaces) do table.insert(list, { id = id, monitor = monitor }) end
  return list
end

o = { workspaces = { slots = 10 } }
hl = {
  get_workspaces = workspace_list,
  get_workspace = function(id) return workspaces[id] and { id = id, monitor = monitor } or nil end,
  timer = function(callback, options)
    local timer = { callback = callback, options = options, enabled = true }
    function timer:set_enabled(enabled) self.enabled = enabled end
    table.insert(timers, timer)
    return timer
  end,
  get_monitor = function(name) return name == monitor.name and monitor or nil end,
  get_monitors = function() return monitors end,
  get_active_monitor = function() return monitor end,
  get_active_workspace = function() return { id = active_id, monitor = monitor } end,
  get_workspace_windows = function(id)
    local windows = {}
    for _, address in ipairs(workspaces[id] or {}) do table.insert(windows, { address = address }) end
    return windows
  end,
  workspace_rule = function(rule)
    table.insert(rules, rule)
    local id = tonumber(rule.workspace)
    persistent[id] = rule.persistent or nil
    if rule.persistent and not workspaces[id] then workspaces[id] = {} end
  end,
  dispatch = function(action) table.insert(dispatched, action) action.apply() end,
  dsp = {
    event = function(data)
      return { kind = "event", data = data, apply = function() end }
    end,
    focus = function(target)
      return { kind = "focus", workspace = target.workspace, apply = function() active_id = tonumber(target.workspace) end }
    end,
    window = {
      move = function(target)
        return { kind = "move", target = target, apply = function()
          local destination = tonumber(target.workspace)
          local address = target.window:gsub("^address:", "")
          for _, windows in pairs(workspaces) do
            for index = #windows, 1, -1 do
              if windows[index] == address then table.remove(windows, index) end
            end
          end
          workspaces[destination] = workspaces[destination] or {}
          table.insert(workspaces[destination], address)
        end }
      end,
    },
    workspace = {
      change_id = function(target)
        return { kind = "change_id", target = target, apply = function()
          local old = tonumber(target.workspace)
          assert(not workspaces[target.id], "change_id to a desktop that already exists: " .. target.id)
          workspaces[target.id], workspaces[old] = workspaces[old], nil
          if active_id == old then active_id = target.id end
        end }
      end,
    },
  },
}

-- Reconstruye el destino de Escape con los eventos que recibe la vista.
local function tracked_origin(origin)
  for _, action in ipairs(dispatched) do
    if action.kind == "event" then
      local previous, current = action.data:match("^omarchy%-spaces%-desktop%-id (%d+) (%d+)$")
      if tonumber(previous) == origin then origin = tonumber(current) end
    end
  end
  return origin
end

local function ids()
  local list = {}
  for id in pairs(workspaces) do table.insert(list, id) end
  table.sort(list)
  return table.concat(list, ",")
end

local function saved()
  local file = io.open(state_home .. "/omarchy-spaces/desktops", "r")
  if not file then return "" end
  local lines = {}
  for line in file:lines() do table.insert(lines, line) end
  file:close()
  return table.concat(lines, ",")
end

local function last_rule(id)
  for index = #rules, 1, -1 do
    if rules[index].workspace == tostring(id) then return rules[index] end
  end
end

reset({ [1] = { "a" }, [2] = { "b" } }, 1)
local desktops = dofile("hypr/desktops.lua")

-- Add: after the last one, persistent, on the monitor and saved.
assert(desktops.add("HDMI-A-1") == 3, "The new desktop goes after the last one")
assert(last_rule(3).persistent == true and last_rule(3).monitor == "HDMI-A-1", "The new one must be persistent on its monitor")
assert(saved() == "3", "The added desktop must be saved: " .. saved())
assert(_G.omarchy_spaces_desktop_add == desktops.add, "The QML adds with omarchy_spaces_desktop_add")

-- A single monitor can have up to 16 desktops, like a Mac: after the tenth
-- comes the eleventh, and with the sixteenth taken, the first gap.
local function filled(count)
  local list = {}
  for id = 1, count do list[id] = {} end
  return list
end
reset(filled(10), 1)
assert(desktops.add("HDMI-A-1") == 11, "With a single monitor, the eleventh desktop follows the tenth")
reset({ [1] = {}, [3] = {}, [16] = {} }, 1)
assert(desktops.add("HDMI-A-1") == 2, "With the last slot taken, the new one goes to the first gap")
reset(filled(16), 1)
assert(desktops.add("HDMI-A-1") == nil, "With all sixteen slots taken, none is added")

-- With several monitors each keeps Omarchy's ten, since 11-20 belong to the next.
monitors = { monitor, { name = "DP-1" } }
reset({ [1] = {}, [3] = {}, [10] = {} }, 1)
assert(desktops.add("HDMI-A-1") == 2, "With several monitors, the tenth is the last slot")
reset(filled(10), 1)
assert(desktops.add("HDMI-A-1") == nil, "With several monitors and all ten slots taken, none is added")

-- A second monitor uses its own block (11-20).
reset({ [1] = {}, [11] = {}, [12] = {} }, 11)
assert(desktops.add() == 13, "The new one goes in the active monitor's block")

-- Remove one from the middle: its windows move to the previous one and the ones above drop.
local state = io.open(state_home .. "/omarchy-spaces/desktops", "w")
state:write("4\n")
state:close()
reset({ [1] = { "a" }, [2] = { "b", "c" }, [3] = { "d" }, [4] = {} }, 1)
desktops = dofile("hypr/desktops.lua")
assert(last_rule(4) and last_rule(4).persistent == true, "On load, added desktops become persistent again")
assert(desktops.remove(2) == true, "A desktop in the middle can be removed")
assert(ids() == "1,2,3,4", "While Hyprland has not deleted 2, the ones above wait: " .. ids())
tick()
assert(table.concat(workspaces[1], ",") == "a,b,c", "The removed desktop's windows move to the previous one: " .. table.concat(workspaces[1], ","))
assert(ids() == "1,2,3", "The ones above must drop one number: " .. ids())
assert(table.concat(workspaces[2], ",") == "d", "3 becomes 2 with its windows")
assert(tracked_origin(2) == 0 and tracked_origin(3) == 2 and tracked_origin(4) == 3,
  "El escritorio eliminado pierde su identidad antes de que otro herede el número")
assert(saved() == "3", "The added desktop that dropped (4 -> 3) must be saved with its new number: " .. saved())
assert(last_rule(3).persistent == true and last_rule(4).persistent == false, "Persistence drops along with the desktop")

-- Remove the first: its windows move to the next one.
reset({ [1] = { "a" }, [2] = { "b" } }, 2)
assert(desktops.remove(1) == true)
tick()
assert(ids() == "1" and table.concat(workspaces[1], ",") == "b,a", "With no previous one, the windows move to the next (which drops to 1): " .. ids())

-- Remove the one being shown: first switch to the destination.
reset({ [1] = { "a" }, [2] = { "b" } }, 2)
assert(desktops.remove(2) == true)
assert(dispatched[1].kind == "focus" and dispatched[1].workspace == "1", "Before removing the visible one, go to the previous one")
assert(active_id == 1, "The destination desktop must end up shown")

-- The only desktop is not removed, and neither is an id that does not exist.
reset({ [1] = { "a" } }, 1)
assert(desktops.remove(1) == false and ids() == "1", "The only desktop cannot be removed")
assert(desktops.remove(7) == false and desktops.remove("x") == false, "A desktop that does not exist is not removed")

-- If Hyprland never deletes the removed one, the ones above keep their number.
reset({ [1] = { "a" }, [2] = { "b" }, [3] = { "c" } }, 1)
persistent[2] = true
hl.workspace_rule = function(rule) table.insert(rules, rule) end
assert(desktops.remove(2) == true)
for _ = 1, 60 do tick() end
assert(ids() == "1,2,3" and table.concat(workspaces[3], ",") == "c", "With 2 not deleted, 3 must not change number")
assert(not timers[1].enabled, "The wait must end after the attempts")
persistent[2] = nil

-- Reorder: the plan rotates the desktops through a free number.
local plan = desktops.reorder_plan({ 1, 2, 3, 4 }, 1, 3, 999)
local steps = {}
for _, rename in ipairs(plan) do table.insert(steps, rename.from .. ">" .. rename.to) end
assert(table.concat(steps, " ") == "1>999 2>1 3>2 999>3", "Plan to the right: " .. table.concat(steps, " "))
plan = desktops.reorder_plan({ 1, 2, 3, 4 }, 4, 2, 999)
steps = {}
for _, rename in ipairs(plan) do table.insert(steps, rename.from .. ">" .. rename.to) end
assert(table.concat(steps, " ") == "4>999 3>4 2>3 999>2", "Plan to the left: " .. table.concat(steps, " "))
assert(#desktops.reorder_plan({ 1, 2 }, 2, 2, 999) == 0 and #desktops.reorder_plan({ 1, 2 }, 5, 1, 999) == 0,
  "With no movement or a desktop that is missing, there is no plan")

-- Reorder in Hyprland: each desktop takes its windows and its persistence along.
hl.workspace_rule = function(rule)
  table.insert(rules, rule)
  local id = tonumber(rule.workspace)
  persistent[id] = rule.persistent or nil
  if rule.persistent and not workspaces[id] then workspaces[id] = {} end
end
state = io.open(state_home .. "/omarchy-spaces/desktops", "w")
state:write("3\n")
state:close()
reset({ [1] = { "a" }, [2] = { "b" }, [3] = {} }, 2)
desktops = dofile("hypr/desktops.lua")
assert(desktops.move(3, 1) == true, "Desktop 3 can be moved to 1's place")
assert(ids() == "1,2,3", "The numbers do not change, only the order: " .. ids())
assert(#workspaces[1] == 0 and workspaces[2][1] == "a" and workspaces[3][1] == "b",
  "The empty one becomes 1 and the others shift one place")
assert(tracked_origin(3) == 1 and tracked_origin(1) == 2 and tracked_origin(2) == 3,
  "El origen sigue tanto al escritorio arrastrado como a los desplazados")
assert(active_id == 3, "The shown desktop stays shown with its new number")
assert(saved() == "1", "The empty added desktop is saved with its new number: " .. saved())
assert(persistent[1] and not persistent[3], "Persistence follows the empty desktop")
assert(_G.omarchy_spaces_desktop_move == desktops.move, "The QML reorders with omarchy_spaces_desktop_move")
assert(desktops.move(1, 11) == false, "No reordering across monitors")
workspaces[999] = {}
assert(desktops.move(1, 2) == false, "With the temporary number taken, no reordering")

-- Rename: the name is saved cleaned and follows the desktop.
local function names_saved()
  local file = io.open(state_home .. "/omarchy-spaces/desktop-names", "r")
  if not file then return "" end
  local text = file:read("a")
  file:close()
  return text
end
reset({ [1] = { "a" }, [2] = { "b" }, [3] = { "c" } }, 1)
assert(desktops.rename(2, "  Trabajo\n en  curso ") == true)
assert(names_saved() == "2\tTrabajo en curso\n", "The name is saved on one line without extra spaces: " .. names_saved())
assert(_G.omarchy_spaces_desktop_rename == desktops.rename, "The QML renames with omarchy_spaces_desktop_rename")
assert(desktops.move(2, 3) == true)
assert(names_saved() == "3\tTrabajo en curso\n", "When reordering, the name follows the desktop: " .. names_saved())
assert(desktops.remove(1) == true)
tick()
assert(names_saved() == "2\tTrabajo en curso\n", "When the number drops, the name drops with it: " .. names_saved())
assert(desktops.remove(2) == true)
assert(names_saved() == "", "When the desktop is removed, its name is deleted: " .. names_saved())
desktops.rename(1, string.rep("á", 40))
local long = names_saved():match("^1\t(.-)\n$")
assert(long and #long <= 60 and utf8.len(long), "A long name is cut without breaking UTF-8")
desktops.rename(1, "   ")
assert(names_saved() == "", "An empty name goes back to Escritorio N")

os.execute("rm -rf '" .. state_home .. "'")
print("Adding, removing and reordering desktops verified: new desktop placement, persistence, saved state, windows and renumbering.")
