local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
local geometry = dofile(directory .. "/window-geometry.lua")
local original_geometry = {}

-- Restores the saved geometry only while the window is still centered; once
-- moved elsewhere (snapped, widened, dragged) it is centered again.
o.rebind("SUPER + ALT + C", "Centrar ventana con el tamaño de apertura", function()
  local window = hl.get_active_window()
  if not window or not window.monitor then return end

  local area = geometry.usable_area(window.monitor)
  local titlebar = geometry.titlebar(window)
  -- OPEN_WIDTH y OPEN_HEIGHT de workspace-modes.lua usan el monitor completo
  -- y miden el cliente. La barra se suma antes de centrar en el área libre.
  local monitor_width, monitor_height = geometry.monitor_size(window.monitor)
  local width = math.min(1100, math.floor(monitor_width * 0.64), area.width)
  local height = math.min(760, math.floor(monitor_height * 0.68), area.height - titlebar)
  local centered = geometry.centered_box(area, width, height + titlebar)

  local original = original_geometry[window.address]
  original_geometry[window.address] = nil
  if original and geometry.fills(window, centered, titlebar) then
    geometry.restore(window, original)
    return
  end

  original_geometry[window.address] = geometry.capture(window)
  geometry.ensure_floating(window)
  geometry.fit(window, centered, titlebar)
end)

hl.on("window.close", function(window)
  original_geometry[window.address] = nil
end)
