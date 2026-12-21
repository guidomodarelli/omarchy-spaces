local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
local geometry = dofile(directory .. "/window-geometry.lua")
local size_tolerance = geometry.size_tolerance
local placements = {}
local placement = {}

-- La posición anterior solo vale mientras la ventana siga en la última
-- zona aplicada. También puede ser un tercio o una zona personalizada.
local function original_geometry(window, titlebar)
  local previous = placements[window.address]
  if previous and geometry.fills(window, previous.box, titlebar) then return previous.original end
end

local function fit(window, box, titlebar, original)
  placements[window.address] = { original = original or geometry.capture(window), box = box }
  geometry.ensure_floating(window)
  geometry.fit(window, box, titlebar)
end

local function matches(position, size, box_position, box_size)
  return math.abs(position - box_position) <= size_tolerance and math.abs(size - box_size) <= size_tolerance
end

-- Returns which half ("start" or "end") the window already occupies on each axis, if any.
local function current_halves(window, area, gaps, titlebar)
  local x, y = window.at.x, window.at.y - titlebar
  local width, height = window.size.x, window.size.y + titlebar
  local horizontal, vertical
  for _, side in ipairs({ "start", "end" }) do
    local box = geometry.tiled_box(area, side, side, gaps)
    if matches(x, width, box.x, box.width) then horizontal = side end
    if matches(y, height, box.y, box.height) then vertical = side end
  end
  return horizontal, vertical
end

local function snap(direction)
  local window = hl.get_active_window()
  if not window or not window.monitor then return end

  local area = geometry.usable_area(window.monitor)
  local gaps = geometry.tiling_gaps()
  local titlebar = geometry.titlebar(window)
  local horizontal, vertical
  local original = original_geometry(window, titlebar)
  if original then
    horizontal, vertical = current_halves(window, area, gaps, titlebar)
  end

  local restore = false
  if direction == "LEFT" or direction == "RIGHT" then
    local side = direction == "LEFT" and "start" or "end"
    if horizontal == side then
      restore = not vertical
      vertical = nil
    end
    horizontal = side
  else
    local side = direction == "UP" and "start" or "end"
    if vertical == side then
      restore = not horizontal
      horizontal = nil
    end
    vertical = side
  end

  if restore then
    placements[window.address] = nil
    geometry.restore(window, original)
    if placement.changed then placement.changed(window) end
    return
  end

  fit(window, geometry.tiled_box(area, horizontal, vertical, gaps), titlebar, original)
  if placement.changed then placement.changed(window, horizontal, vertical) end
end

-- Un ajuste desde el selector tiene la misma memoria de restauración que
-- Super + flechas. No perder el tamaño previo al volver a activar el grupo.
function placement.apply(window, box)
  local titlebar = geometry.titlebar(window)
  fit(window, box, titlebar, original_geometry(window, titlebar))
  hl.dispatch(hl.dsp.window.alter_zorder({ window = window, mode = "top" }))
end

hl.on("window.close", function(window)
  placements[window.address] = nil
end)

for direction, description in pairs({
  LEFT = "Acomodar ventana a la izquierda",
  RIGHT = "Acomodar ventana a la derecha",
  UP = "Acomodar ventana arriba",
  DOWN = "Acomodar ventana abajo",
}) do
  o.rebind("SUPER + " .. direction, description, function() snap(direction) end)
end

return placement
