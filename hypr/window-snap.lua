local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
local geometry = dofile(directory .. "/window-geometry.lua")
local size_tolerance = geometry.size_tolerance
local unsnapped = {}
local placement = {}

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
  local original = unsnapped[window.address]
  if original and window.floating and (window.fullscreen or 0) == 0 then
    horizontal, vertical = current_halves(window, area, gaps, titlebar)
  end
  if not horizontal and not vertical then
    original = geometry.capture(window)
    unsnapped[window.address] = original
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
    unsnapped[window.address] = nil
    geometry.restore(window, original)
    return
  end

  geometry.ensure_floating(window)
  geometry.fit(window, geometry.tiled_box(area, horizontal, vertical, gaps), titlebar)
end

-- Un ajuste desde el selector tiene la misma memoria de restauración que
-- Super + flechas. No perder el tamaño previo al volver a activar el grupo.
function placement.apply(window, box)
  local titlebar = geometry.titlebar(window)
  if not unsnapped[window.address] then unsnapped[window.address] = geometry.capture(window) end
  geometry.ensure_floating(window)
  geometry.fit(window, box, titlebar)
  hl.dispatch(hl.dsp.window.alter_zorder({ window = window, mode = "top" }))
end

hl.on("window.close", function(window)
  unsnapped[window.address] = nil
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
