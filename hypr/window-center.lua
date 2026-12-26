local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
local geometry = dofile(directory .. "/window-geometry.lua")
local original_geometry = {}

-- Restores the saved geometry only while the window is still centered; once
-- moved elsewhere (snapped, widened, dragged) it is centered again.
o.rebind("SUPER + ALT + C", "Centrar ventana al 80 %", function()
  local window = hl.get_active_window()
  if not window or not window.monitor then return end

  local area = geometry.usable_area(window.monitor)
  local centered = geometry.centered_box(area)
  local titlebar = geometry.titlebar(window)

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
