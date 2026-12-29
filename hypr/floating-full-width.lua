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

local function still_maximized(window)
  local previous = maximized[window.address]
  return previous and fills_screen(window, previous.area, previous.titlebar)
end

local function update_frame(window, follow_area)
  -- En pantalla completa Hyprland sustituye la geometría flotante. Esperar
  -- a que la devuelva antes de decidir si se abandonó el maximizado.
  if (window.fullscreen or 0) ~= 0 then return end
  local monitor = window.monitor
  local area = monitor and geometry.usable_area(monitor)
  local titlebar = geometry.titlebar(window)
  local full = area ~= nil and fills_screen(window, area, titlebar)
  local tagged = o.has_tag(window, frame_tag)
  local previous = maximized[window.address]
  local changed = previous and area and (previous.titlebar ~= titlebar or previous.area.x ~= area.x
    or previous.area.y ~= area.y or previous.area.width ~= area.width or previous.area.height ~= area.height)

  -- Al reiniciar la barra, la reserva del monitor desaparece y vuelve.
  -- Reajustar solo si la ventana conserva la última posición maximizada.
  -- geometry.fit vuelve por spaces_update_frame sin solicitar otro ajuste.
  if follow_area and tagged and area and window.floating
      and ((changed and still_maximized(window)) or (not previous and not full)) then
    geometry.fit(window, area, titlebar)
    return
  end
  if not full then
    maximized[window.address] = nil
  elseif not previous or changed then
    maximized[window.address] = { window = window, area = area, titlebar = titlebar }
  end
  if tagged ~= full then
    hl.dispatch(hl.dsp.window.tag({ window = window, tag = (full and "+" or "-") .. frame_tag }))
  end
end
local inspection
inspection = hl.timer(function()
  for _, state in pairs(maximized) do update_frame(state.window, true) end
  if not next(maximized) then inspection:set_enabled(false) end
end, { type = "repeat", timeout = 200 })
inspection:set_enabled(false)

function o.spaces_update_frame(window, follow_area)
  update_frame(window, follow_area)
  inspection:set_enabled(next(maximized) ~= nil)
end

-- Las etiquetas de la ventana sobreviven a una recarga de Hyprland. Guardar
-- solo los cuatro enteros de la posición previa permite restaurar después de
-- cambiar el tema, sin archivos ni direcciones de ventanas recicladas.
local restore_prefix = "spaces_restore_"
local suspended_prefix = "spaces_suspended_"
local function remember(window, prefix, x, y, width, height)
  -- La reserva del monitor también puede llegar con formato decimal.
  local tag = prefix .. string.format("%.0f_%.0f_%.0f_%.0f", x, y, width, height)
  hl.dispatch(hl.dsp.window.tag({ window = window, tag = "+" .. tag }))
end
local function take_box(window, prefix)
  for _, tag in ipairs(window.tags or {}) do
    local x, y, width, height = tag:match("^" .. prefix .. "(%-?%d+)_(%-?%d+)_(%d+)_(%d+)$")
    if x then
      hl.dispatch(hl.dsp.window.tag({ window = window, tag = "-" .. tag }))
      return { x = tonumber(x), y = tonumber(y), width = tonumber(width), height = tonumber(height) }
    end
  end
end

-- No conservar una etiqueta obsoleta si se recarga justo después de arrastrar.
hl.on("config.unload", function()
  for _, state in pairs(maximized) do
    local window, area = state.window, state.area
    if (window.fullscreen or 0) ~= 0 then
      -- La posición flotante solo se podrá comprobar al salir de pantalla
      -- completa. Conservar el rectángulo del cliente sin la barra del título.
      remember(window, suspended_prefix, area.x, area.y + state.titlebar, area.width, area.height - state.titlebar)
    elseif not still_maximized(window) then
      update_frame(window)
    end
  end
end)
hl.on("config.reloaded", function()
  for _, window in ipairs(hl.get_windows({ mapped = true, floating = true })) do
    local suspended = take_box(window, suspended_prefix)
    if suspended then maximized[window.address] = { window = window, area = suspended, titlebar = 0 } end
    update_frame(window, true)
  end
  inspection:set_enabled(next(maximized) ~= nil)
end)

local function toggle_width(window)
  local monitor = window.monitor
  if not monitor then return end

  local area = geometry.usable_area(monitor)
  local titlebar = geometry.titlebar(window)
  local original = take_box(window, restore_prefix)
  if fills_screen(window, area, titlebar) or still_maximized(window) then
    if original then
      geometry.set(window, original)
    else
      -- Ventanas que ya estaban maximizadas al instalar Spaces.
      local fallback_ratio = 0.8
      local box = geometry.centered_box(area, math.floor(area.width * fallback_ratio), math.floor(area.height * fallback_ratio))
      geometry.fit(window, box, titlebar)
    end
    return
  end

  remember(window, restore_prefix, window.at.x, window.at.y, window.size.x, window.size.y)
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
  if window.floating and window.fullscreen == 0 then o.spaces_update_frame(window, true) end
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
