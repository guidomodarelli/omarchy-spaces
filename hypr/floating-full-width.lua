local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
local geometry = dofile(directory .. "/window-geometry.lua")

-- El maximizado de Spaces sigue siendo flotante para poder superponer otras
-- ventanas. La regla nativa por sí sola solo cubre el modo mosaico.
local frame_tag = "spaces-full-width"
hl.window_rule({ name = frame_tag, match = { tag = frame_tag, float = true },
  border_size = 0, rounding = 0, no_shadow = true })
hl.window_rule({ name = "spaces-maximized", match = { fullscreen_state_internal = 1 },
  border_size = 0, rounding = 0, no_shadow = true })
hl.workspace_rule({ workspace = "f[1]", gaps_out = 0 })

-- Hyprland no emite un evento Lua al mover a mano. Revisar únicamente las
-- ventanas sin marco y detener el reloj cuando se restaura la última.
local maximized = {}

-- La terminal puede ajustar el tamaño a celdas. El origen sí debe coincidir
-- para distinguir el maximizado de un arrastre o una zona con márgenes.
local function fills_screen(window, area, titlebar)
  return window.at.x == area.x and window.at.y == area.y + titlebar
    and geometry.fills(window, area, titlebar)
end

local function update_frame(window)
  local monitor = window.monitor
  local area = monitor and geometry.usable_area(monitor)
  local titlebar = geometry.titlebar(window)
  local full = area ~= nil and fills_screen(window, area, titlebar)
  maximized[window.address] = full and window or nil
  if o.has_tag(window, frame_tag) ~= full then
    hl.dispatch(hl.dsp.window.tag({ window = window, tag = (full and "+" or "-") .. frame_tag }))
  end
end
local inspection
inspection = hl.timer(function()
  for _, window in pairs(maximized) do update_frame(window) end
  if not next(maximized) then inspection:set_enabled(false) end
end, { type = "repeat", timeout = 200 })
inspection:set_enabled(false)

function o.spaces_update_frame(window)
  update_frame(window)
  inspection:set_enabled(next(maximized) ~= nil)
end
hl.on("config.reloaded", function()
  for _, window in ipairs(hl.get_windows({ mapped = true, floating = true })) do
    o.spaces_update_frame(window)
  end
end)

-- Las etiquetas de la ventana sobreviven a una recarga de Hyprland. Guardar
-- solo los cuatro enteros de la posición previa permite restaurar después de
-- cambiar el tema, sin archivos ni direcciones de ventanas recicladas.
local restore_prefix = "spaces_restore_"
local function take_original(window)
  for _, tag in ipairs(window.tags or {}) do
    local x, y, width, height = tag:match("^" .. restore_prefix .. "(%-?%d+)_(%-?%d+)_(%d+)_(%d+)$")
    if x then
      hl.dispatch(hl.dsp.window.tag({ window = window, tag = "-" .. tag }))
      return { x = tonumber(x), y = tonumber(y), width = tonumber(width), height = tonumber(height) }
    end
  end
end

local function toggle_width(window)
  local monitor = window.monitor
  if not monitor then return end

  local area = geometry.usable_area(monitor)
  local titlebar = geometry.titlebar(window)
  local original = take_original(window)
  if fills_screen(window, area, titlebar) then
    if original then
      geometry.set(window, original)
    else
      -- Ventanas que ya estaban maximizadas al instalar Spaces.
      geometry.fit(window, geometry.centered_box(area), titlebar)
    end
    return
  end

  local tag = restore_prefix .. table.concat({ window.at.x, window.at.y, window.size.x, window.size.y }, "_")
  hl.dispatch(hl.dsp.window.tag({ window = window, tag = "+" .. tag }))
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
  if window.floating and window.fullscreen == 0 then o.spaces_update_frame(window) end
  if not window.floating or window.fullscreen ~= 1 then return end
  hl.timer(function()
    if not window.mapped or not window.floating or window.fullscreen ~= 1 then return end
    hl.dispatch(hl.dsp.window.fullscreen({ window = window, mode = "maximized", action = "unset" }))
    if window.fullscreen == 0 then toggle_width(window) end
  end, { type = "oneshot", timeout = 1 })
end)

hl.on("window.close", function(window)
  maximized[window.address] = nil
end)
