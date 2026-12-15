local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
local geometry = dofile(directory .. "/window-geometry.lua")
local original_geometry = {}

-- Restores the saved geometry only while the window still fills the width it
-- was given; once moved elsewhere (snapped, centered, dragged) it widens again.
local function toggle_width(window)
  local monitor = window.monitor
  if not monitor then return end

  local area = geometry.usable_area(monitor)
  local titlebar = geometry.titlebar(window)
  local original = original_geometry[window.address]
  original_geometry[window.address] = nil
  if original and geometry.fills(window, area, titlebar) then
    geometry.set(window, original)
    return
  end

  original_geometry[window.address] = {
    x = window.at.x, y = window.at.y, width = window.size.x, height = window.size.y,
  }
  geometry.fit(window, area, titlebar)
end

o.rebind("SUPER + ALT + F", "Ancho completo", function()
  local window = hl.get_active_window()
  if not window then return end
  if window.floating and (window.fullscreen or 0) == 0 then
    toggle_width(window)
  else
    hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized" }))
  end
end)

-- A double-click on a native or app-drawn title bar enters maximize mode first.
-- Let Hyprland restore the unmaximized geometry before resizing or toggling back.
hl.on("window.fullscreen", function(window)
  if not window.floating or window.fullscreen ~= 1 then return end
  hl.timer(function()
    if not window.mapped or not window.floating or window.fullscreen ~= 1 then return end
    hl.dispatch(hl.dsp.window.fullscreen({ window = window, mode = "maximized", action = "unset" }))
    if window.fullscreen == 0 then toggle_width(window) end
  end, { type = "oneshot", timeout = 1 })
end)

hl.on("window.close", function(window)
  original_geometry[window.address] = nil
end)
