-- Agregar y quitar escritorios como en la Mac, desde la barra de escritorios
-- del selector de ventanas (workspace-overview.qml).
--
-- Hyprland borra un escritorio vacío apenas se deja de ver, así que uno
-- agregado se marca persistente (una regla de escritorio) y queda aunque no
-- tenga ventanas. Los agregados se guardan en un archivo de estado para que
-- vuelvan al recargar Hyprland o al iniciar sesión.
--
-- - Agregar: un escritorio vacío después del último del monitor.
-- - Quitar: sus ventanas pasan al escritorio anterior (o al siguiente, si era
--   el primero) y los escritorios de más arriba bajan un número, para que no
--   quede un hueco: el 4 pasa a ser el 3, como en la Mac.
-- - Reordenar: un escritorio pasa al lugar de otro con sus ventanas, y los del
--   medio corren un lugar. Los números siguen el orden nuevo.
-- - Renombrar: un nombre propio en lugar de "Escritorio N", guardado en
--   names_file (id, tabulación, nombre), que lee el QML. Sigue al escritorio
--   al reordenar o renumerar, y se borra al quitarlo.
--
-- El QML llama a las funciones globales de abajo con Hyprland.dispatch.

local slots = (o.workspaces and o.workspaces.slots) or 10
-- Funciones globales que llama el QML.
local add_function = "omarchy_spaces_desktop_add"
local remove_function = "omarchy_spaces_desktop_remove"
local move_function = "omarchy_spaces_desktop_move"
local rename_function = "omarchy_spaces_desktop_rename"
-- Largo máximo de un nombre, en bytes.
local name_max_bytes = 60
-- Número de paso para reordenar: al rotar los escritorios, uno queda acá un
-- momento mientras los demás corren un lugar. Fuera de todo bloque de monitor.
local parking_id = 999
local state_directory = (os.getenv("XDG_STATE_HOME") or ((os.getenv("HOME") or "") .. "/.local/state")) .. "/omarchy-spaces"
local state_file = state_directory .. "/desktops"
local names_file = state_directory .. "/desktop-names"
-- Hyprland borra el escritorio quitado un instante después, y hasta entonces
-- su número está tomado: la renumeración lo espera, revisando cada
-- renumber_interval_ms, hasta renumber_attempts veces.
local renumber_interval_ms = 20
local renumber_attempts = 50

-- Escritorios agregados (id -> true): persistentes aunque queden vacíos.
local added = {}
-- Nombres propios (id -> nombre).
local names = {}
local shift_down_when_gone

local function regular(workspace) return workspace and workspace.id and workspace.id > 0 end

local function block_of(id) return (id - 1) // slots end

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
    log_error("no se pudo guardar " .. names_file)
    return
  end
  for _, id in ipairs(ids) do file:write(id, "\t", names[id], "\n") end
  file:close()
end

-- Un nombre en una línea, sin espacios de más y no más largo que el máximo
-- (sin cortar un carácter UTF-8 por la mitad). Vacío es "sin nombre".
local function clean_name(name)
  local text = tostring(name or ""):gsub("%c", " "):gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
  if #text > name_max_bytes then
    text = text:sub(1, name_max_bytes)
    -- Saca los bytes de continuación sueltos y el inicio de un carácter cortado.
    while #text > 0 and text:byte(#text) >= 0x80 and text:byte(#text) < 0xC0 do text = text:sub(1, -2) end
    if #text > 0 and text:byte(#text) >= 0xC0 then text = text:sub(1, -2) end
  end
  return text
end

--- Le pone un nombre a un escritorio; vacío vuelve a "Escritorio N".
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
    log_error("no se pudo guardar " .. state_file)
    return
  end
  for _, id in ipairs(ids) do file:write(id, "\n") end
  file:close()
end

local function set_persistent(id, persistent)
  hl.workspace_rule({ workspace = tostring(id), persistent = persistent })
end

-- Escritorios del bloque del monitor (ids), en orden.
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
  local active = hl.get_active_workspace()
  return regular(active) and block_of(active.id) or 0
end

--- Agrega un escritorio vacío después del último del monitor (el activo si
--- no se nombra ninguno). Devuelve su id, o nil si el bloque está lleno.
local function add_desktop(monitor_name)
  local monitor = monitor_named(monitor_name)
  local block = monitor_block(monitor)
  local ids = block_ids(block)
  local first, last = block * slots + 1, block * slots + slots
  local id = (ids[#ids] or block * slots) + 1
  if id > last then
    -- Sin lugar al final, el primer hueco del bloque.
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

-- Baja un número los escritorios de arriba (de abajo hacia arriba) para llenar
-- el hueco del quitado, con su persistencia. Cada número nuevo tiene que estar
-- libre antes del cambio: por eso la persistencia se mueve después, porque
-- marcar persistente un número libre crea ese escritorio.
local function shift_down(ids)
  for _, old in ipairs(ids) do
    local new = old - 1
    hl.dispatch(hl.dsp.workspace.change_id({ workspace = tostring(old), id = new }))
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
-- Espera a que Hyprland borre el escritorio quitado y después baja los de arriba.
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
      log_error("el escritorio " .. removed_id .. " no se borró; los de arriba quedan con su número")
      return
    end
    shift_down(ids)
  end, { timeout = renumber_interval_ms, type = "repeat" })
end

--- Quita un escritorio: sus ventanas pasan al anterior (o al siguiente) y los
--- de más arriba del mismo monitor bajan un número. No quita el único.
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

  -- Si se está viendo, primero se va al de destino.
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

  local above = {}
  for position = index + 1, #ids do table.insert(above, ids[position]) end
  if #above > 0 then shift_down_when_gone(id, above) end
  return true
end

--- Cambios de número para llevar el escritorio from_id al lugar de to_id,
--- corriendo un lugar los del medio, dentro de ids (los del monitor, en orden).
--- Es una rotación: from_id espera en parking mientras los demás corren, así
--- cada número nuevo ya está libre cuando se usa. Vacía si no hay que mover.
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

--- Lleva el escritorio from_id al lugar de to_id (mismo monitor), con sus
--- ventanas y su persistencia.
local function move_desktop(from_id, to_id)
  from_id, to_id = tonumber(from_id), tonumber(to_id)
  if not from_id or not to_id or block_of(from_id) ~= block_of(to_id) then return false end
  if hl.get_workspace(parking_id) then
    log_error("el número de paso " .. parking_id .. " está ocupado; no se reordena")
    return false
  end
  local plan = reorder_plan(block_ids(block_of(from_id)), from_id, to_id, parking_id)
  if #plan == 0 then return false end
  local persistent, moved_names = {}, {}
  for _, rename in ipairs(plan) do
    hl.dispatch(hl.dsp.workspace.change_id({ workspace = tostring(rename.from), id = rename.to }))
    persistent[rename.to] = added[rename.from] or persistent[rename.from] or false
    moved_names[rename.to] = names[rename.from] or moved_names[rename.from] or false
  end
  -- La persistencia sigue a cada escritorio, después de los cambios de número
  -- (marcar persistente un número libre crearía ese escritorio).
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
