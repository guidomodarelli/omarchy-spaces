-- El botón verde es el tercero desde la izquierda en la barra de Spaces.
-- Consultar el compositor en memoria, sin procesos externos ni capturas.
local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
local panel_open = dofile(directory .. "/desktop-layers.lua")
local previous, samples
local button_size, gap, padding, height = 14, 8, 10, 30
local function target()
  local window = hl.get_active_window()
  if not window or not window.floating or window.pinned or window.fullscreen ~= 0
      or not window.visible or not o.has_tag(window, "omarchy-titlebar") or o.has_tag(window, "pip") then return end
  local point = hl.get_cursor_pos()
  if not point then return end
  local right = window.at.x + padding + 3 * button_size + 2 * gap
  local bottom = window.at.y - (height - button_size) / 2
  if point.x >= right - button_size and point.x < right and point.y >= bottom - button_size and point.y < bottom then
    return window.address
  end
end

hl.timer(function()
  local address = target()
  if not address or address ~= previous then
    previous, samples = address, 0
    return
  end
  if samples >= 3 then return end
  samples = samples + 1
  if samples == 3 and hl.get_current_submap() == "" then
    if not panel_open(hl.get_layers()) then omarchy_spaces_picker() end
  end
end, { type = "repeat", timeout = 180 })
