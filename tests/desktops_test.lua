-- Verifica agregar y quitar escritorios como en la Mac
-- (hypr/desktops.lua): dónde va uno nuevo, que queda
-- persistente y guardado, y que al quitar uno sus ventanas pasan al anterior y
-- los de arriba bajan un número.
-- Correr desde la raíz del repo: lua tests/desktops_test.lua

local state_home = os.tmpname()
os.remove(state_home)
local real_getenv = os.getenv
os.getenv = function(name)
  if name == "XDG_STATE_HOME" then return state_home end
  return real_getenv(name)
end

local monitor = { name = "HDMI-A-1" }
-- Escritorios de Hyprland (id -> ventanas) y el activo.
local workspaces, active_id
local rules, dispatched
-- Escritorios persistentes (id -> true) y timers creados por el módulo.
local persistent, timers = {}, {}

local function reset(ids, active)
  workspaces = {}
  for id, windows in pairs(ids) do workspaces[id] = windows end
  active_id = active
  rules, dispatched, timers = {}, {}, {}
end

-- Como Hyprland, borra un escritorio vacío, no persistente y que no se ve, pero
-- un instante después y no en el acto: hasta entonces su número está tomado.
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
          assert(not workspaces[target.id], "change_id a un escritorio que ya existe: " .. target.id)
          workspaces[target.id], workspaces[old] = workspaces[old], nil
          if active_id == old then active_id = target.id end
        end }
      end,
    },
  },
}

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

-- Agregar: después del último, persistente, en el monitor y guardado.
assert(desktops.add("HDMI-A-1") == 3, "El escritorio nuevo va después del último")
assert(last_rule(3).persistent == true and last_rule(3).monitor == "HDMI-A-1", "El nuevo debe quedar persistente en su monitor")
assert(saved() == "3", "El escritorio agregado debe guardarse: " .. saved())
assert(_G.omarchy_spaces_desktop_add == desktops.add, "El QML agrega con omarchy_spaces_desktop_add")

-- Con el bloque lleno hasta el final, el primer hueco.
reset({ [1] = {}, [3] = {}, [10] = {} }, 1)
assert(desktops.add("HDMI-A-1") == 2, "Con el último lugar ocupado, el nuevo va al primer hueco")
reset({ [1] = {}, [2] = {}, [3] = {}, [4] = {}, [5] = {}, [6] = {}, [7] = {}, [8] = {}, [9] = {}, [10] = {} }, 1)
assert(desktops.add("HDMI-A-1") == nil, "Con los diez lugares ocupados no se agrega ninguno")

-- Un segundo monitor usa su propio bloque (11-20).
reset({ [1] = {}, [11] = {}, [12] = {} }, 11)
assert(desktops.add() == 13, "El nuevo va en el bloque del monitor activo")

-- Quitar uno del medio: sus ventanas pasan al anterior y los de arriba bajan.
local state = io.open(state_home .. "/omarchy-spaces/desktops", "w")
state:write("4\n")
state:close()
reset({ [1] = { "a" }, [2] = { "b", "c" }, [3] = { "d" }, [4] = {} }, 1)
desktops = dofile("hypr/desktops.lua")
assert(last_rule(4) and last_rule(4).persistent == true, "Al cargar, los agregados vuelven a ser persistentes")
assert(desktops.remove(2) == true, "Se puede quitar un escritorio del medio")
assert(ids() == "1,2,3,4", "Mientras Hyprland no borra el 2, los de arriba esperan: " .. ids())
tick()
assert(table.concat(workspaces[1], ",") == "a,b,c", "Las ventanas del quitado pasan al anterior: " .. table.concat(workspaces[1], ","))
assert(ids() == "1,2,3", "Los de arriba deben bajar un número: " .. ids())
assert(table.concat(workspaces[2], ",") == "d", "El 3 pasa a ser el 2 con sus ventanas")
assert(saved() == "3", "El agregado que bajó (4 -> 3) debe guardarse con su número nuevo: " .. saved())
assert(last_rule(3).persistent == true and last_rule(4).persistent == false, "La persistencia baja con el escritorio")

-- Quitar el primero: sus ventanas pasan al siguiente.
reset({ [1] = { "a" }, [2] = { "b" } }, 2)
assert(desktops.remove(1) == true)
tick()
assert(ids() == "1" and table.concat(workspaces[1], ",") == "b,a", "Sin anterior, las ventanas pasan al siguiente (y él baja a 1): " .. ids())

-- Quitar el que se está viendo: primero se va al de destino.
reset({ [1] = { "a" }, [2] = { "b" } }, 2)
assert(desktops.remove(2) == true)
assert(dispatched[1].kind == "focus" and dispatched[1].workspace == "1", "Antes de quitar el visible hay que ir al anterior")
assert(active_id == 1, "Debe quedar a la vista el escritorio de destino")

-- El único escritorio no se quita, y un id que no existe tampoco.
reset({ [1] = { "a" } }, 1)
assert(desktops.remove(1) == false and ids() == "1", "El único escritorio no se puede quitar")
assert(desktops.remove(7) == false and desktops.remove("x") == false, "Un escritorio que no existe no se quita")

-- Si Hyprland nunca borra el quitado, los de arriba quedan con su número.
reset({ [1] = { "a" }, [2] = { "b" }, [3] = { "c" } }, 1)
persistent[2] = true
hl.workspace_rule = function(rule) table.insert(rules, rule) end
assert(desktops.remove(2) == true)
for _ = 1, 60 do tick() end
assert(ids() == "1,2,3" and table.concat(workspaces[3], ",") == "c", "Sin borrarse el 2, el 3 no debe cambiar de número")
assert(not timers[1].enabled, "La espera debe terminar después de los intentos")
persistent[2] = nil

-- Reordenar: el plan rota los escritorios pasando por un número libre.
local plan = desktops.reorder_plan({ 1, 2, 3, 4 }, 1, 3, 999)
local steps = {}
for _, rename in ipairs(plan) do table.insert(steps, rename.from .. ">" .. rename.to) end
assert(table.concat(steps, " ") == "1>999 2>1 3>2 999>3", "Plan hacia la derecha: " .. table.concat(steps, " "))
plan = desktops.reorder_plan({ 1, 2, 3, 4 }, 4, 2, 999)
steps = {}
for _, rename in ipairs(plan) do table.insert(steps, rename.from .. ">" .. rename.to) end
assert(table.concat(steps, " ") == "4>999 3>4 2>3 999>2", "Plan hacia la izquierda: " .. table.concat(steps, " "))
assert(#desktops.reorder_plan({ 1, 2 }, 2, 2, 999) == 0 and #desktops.reorder_plan({ 1, 2 }, 5, 1, 999) == 0,
  "Sin movimiento o con un escritorio que no está, no hay plan")

-- Reordenar en Hyprland: cada escritorio se lleva sus ventanas y su persistencia.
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
assert(desktops.move(3, 1) == true, "Se puede llevar el 3 al lugar del 1")
assert(ids() == "1,2,3", "Los números no cambian, solo el orden: " .. ids())
assert(#workspaces[1] == 0 and workspaces[2][1] == "a" and workspaces[3][1] == "b",
  "El vacío pasa a ser el 1 y los demás corren un lugar")
assert(active_id == 3, "El escritorio que se ve sigue a la vista con su número nuevo")
assert(saved() == "1", "El agregado vacío se guarda con su número nuevo: " .. saved())
assert(persistent[1] and not persistent[3], "La persistencia sigue al escritorio vacío")
assert(_G.omarchy_spaces_desktop_move == desktops.move, "El QML reordena con omarchy_spaces_desktop_move")
assert(desktops.move(1, 11) == false, "No se reordena entre monitores")
workspaces[999] = {}
assert(desktops.move(1, 2) == false, "Con el número de paso ocupado no se reordena")

-- Renombrar: el nombre se guarda limpio y sigue al escritorio.
local function names_saved()
  local file = io.open(state_home .. "/omarchy-spaces/desktop-names", "r")
  if not file then return "" end
  local text = file:read("a")
  file:close()
  return text
end
reset({ [1] = { "a" }, [2] = { "b" }, [3] = { "c" } }, 1)
assert(desktops.rename(2, "  Trabajo\n en  curso ") == true)
assert(names_saved() == "2\tTrabajo en curso\n", "El nombre se guarda en una línea y sin espacios de más: " .. names_saved())
assert(_G.omarchy_spaces_desktop_rename == desktops.rename, "El QML renombra con omarchy_spaces_desktop_rename")
assert(desktops.move(2, 3) == true)
assert(names_saved() == "3\tTrabajo en curso\n", "Al reordenar, el nombre sigue al escritorio: " .. names_saved())
assert(desktops.remove(1) == true)
tick()
assert(names_saved() == "2\tTrabajo en curso\n", "Al bajar de número, el nombre baja con él: " .. names_saved())
assert(desktops.remove(2) == true)
assert(names_saved() == "", "Al quitar el escritorio, su nombre se borra: " .. names_saved())
desktops.rename(1, string.rep("á", 40))
local long = names_saved():match("^1\t(.-)\n$")
assert(long and #long <= 60 and utf8.len(long), "Un nombre largo se corta sin romper UTF-8")
desktops.rename(1, "   ")
assert(names_saved() == "", "Un nombre vacío vuelve a Escritorio N")

os.execute("rm -rf '" .. state_home .. "'")
print("Agregar, quitar y reordenar escritorios verificado: lugar del nuevo, persistencia, estado guardado, ventanas y renumeración.")
