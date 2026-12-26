local modifier_release = ...
local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
local geometry = dofile(directory .. "/window-geometry.lua")
local placement = dofile(directory .. "/window-snap.lua")
local compiled_library = dofile(directory .. "/compiled-library.lua")
local drag = compiled_library("snap", "observer.so", { "hyprland", "hyprutils" })
if drag then hl.plugin.load(drag) end

local namespace = "omarchy-spaces-snap"
hl.layer_rule({ match = { namespace = "^" .. namespace .. "$" }, no_anim = true, animation = "none" })
hl.layer_rule({ match = { namespace = "^omarchy-spaces-divider$" }, no_anim = true, animation = "none" })
local function send(...)
  hl.dispatch(hl.dsp.event(namespace .. " " .. table.concat({ ... }, " ")))
end
local group_action = loadfile(directory .. "/snap-groups.lua")(placement, geometry, send)

-- La previsualización usa la misma área que los atajos, incluidos los márgenes
-- asimétricos y las barras de escritorio, en píxeles lógicos del monitor.
function _G.omarchy_spaces_snap_metrics()
  local gaps = geometry.tiling_gaps()
  for _, monitor in ipairs(hl.get_monitors()) do
    local area = geometry.usable_area(monitor)
    send("area", monitor.name, area.x - monitor.x, area.y - monitor.y, area.width, area.height,
      gaps.outer.left, gaps.outer.top, gaps.outer.right, gaps.outer.bottom,
      gaps.inner.left, gaps.inner.top, gaps.inner.right, gaps.inner.bottom, gaps.border)
  end
end

local function usable(window)
  return window and window.mapped and not window.hidden and window.workspace and (window.workspace.id or 0) > 0
    and window.monitor and not window.pinned
end

-- Esperar a que se suelte Super permite encadenar izquierda + arriba sin
-- poner una capa de teclado delante de la ventana que se está acomodando.
local pending
placement.changed = function(window, horizontal, vertical)
  pending = nil
  send("reset", window.address)
  if usable(window) and (horizontal or vertical) then
    pending = { address = window.address, workspace = window.workspace.id,
      horizontal = horizontal or "full", vertical = vertical or "full" }
  end
end

modifier_release.on_release(function(modifier)
  if modifier ~= "SUPER" or not pending then return end
  local selection = pending
  pending = nil
  local window = hl.get_active_window()
  if usable(window) and window.address == selection.address and window.workspace.id == selection.workspace
      and hl.get_current_submap() ~= "omarchy-spaces-overview" then
    omarchy_spaces_snap_metrics()
    send("key", window.address, window.monitor.name, selection.horizontal, selection.vertical)
  end
end)

function omarchy_spaces_picker()
  pending = nil
  local window = hl.get_active_window()
  if not usable(window) then return end
  omarchy_spaces_snap_metrics()
  send("open", window.address, window.monitor.name)
end
o.bind("SUPER + Z", "Elegir una distribución de ventanas", omarchy_spaces_picker)

local function integer(value)
  return type(value) == "number" and math.tointeger(value) ~= nil
end

-- Validar el lote entero antes de mover la primera ventana. El usuario puede
-- cerrar una, cambiar de escritorio o desenchufar el monitor durante la selección.
local function resolve(workspace_id, items, dropped)
  if not integer(workspace_id) or workspace_id <= 0 or type(items) ~= "table" or #items < 1 then return end
  local workspace = hl.get_workspace(workspace_id)
  local monitor = workspace and workspace.monitor
  if not monitor or not monitor.active_workspace or monitor.active_workspace.id ~= workspace_id then return end
  local area = geometry.usable_area(monitor)
  local matches, seen = {}, {}
  for _, item in ipairs(items) do
    if type(item) ~= "table" or type(item.address) ~= "string" or not item.address:match("^0x%x+$") or seen[item.address] then return end
    local window = hl.get_window("address:" .. item.address)
    if not usable(window)
        or (item.stable and tostring(window.stable_id) ~= item.stable) then return end
    -- Hyprland decide el monitor por el centro de la ventana. Al soltar en
    -- un borde compartido, la vista previa sigue al puntero y puede cruzar antes.
    if window.workspace.id ~= workspace_id then
      local source = window.monitor.active_workspace
      if not dropped or #items ~= 1 or window.monitor.name == monitor.name
          or not source or source.id ~= window.workspace.id then return end
    end
    if not integer(item.x) or not integer(item.y) or not integer(item.width) or not integer(item.height)
        or item.width < 1 or item.height < 1 or item.x < area.x or item.y < area.y
        or item.x + item.width > area.x + area.width or item.y + item.height > area.y + area.height then return end
    seen[item.address] = true
    table.insert(matches, { window = window, box = item })
  end
  return matches
end

function _G.omarchy_spaces_snap_apply(request, workspace_id, items, dropped, action)
  if not integer(request) then return end
  local matches = resolve(workspace_id, items, dropped)
  if not matches then
    send("rejected", request)
    return
  end
  if action and action ~= "place" then
    send(group_action(action, matches), request)
    return
  end
  for _, match in ipairs(matches) do
    if match.window.workspace.id ~= workspace_id then
      hl.dispatch(hl.dsp.window.move({ window = match.window, workspace = tostring(workspace_id), follow = false }))
      if match.window.workspace.id ~= workspace_id then
        send("rejected", request)
        return
      end
    end
    placement.apply(match.window, match.box)
  end
  hl.dispatch(hl.dsp.focus({ window = matches[#matches].window }))
  send("applied", request)
end
