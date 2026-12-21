-- El borde activo de Omarchy usa el acento del tema. Aclararlo como en
-- WindowPreview y dejar que el compositor siga el foco, incluso con el mouse.
local gradient = hl.get_config("general.col.active_border")
local accent = gradient and gradient.colors and gradient.colors[1]
if type(accent) == "number" then accent = string.format("0x%08X", accent) end
local rgb = type(accent) == "string" and accent:match("^0[xX]%x%x(%x%x%x%x%x%x)$")
if not rgb then return end

local brightness = 1.24
local highlight = rgb:gsub("%x%x", function(channel)
  return string.format("%02x", math.min(255, math.floor(tonumber(channel, 16) * brightness + 0.5)))
end)

-- La sombra exterior deja libre el contenido. Mantener el color de sombra
-- de Omarchy en las ventanas que quedan detrás.
hl.config({
  general = { col = { active_border = "#" .. highlight } },
  decoration = {
    shadow = {
      enabled = true,
      color = "rgba(" .. highlight .. "0a)",
      color_inactive = "rgba(00000035)",
      range = 26,
      render_power = 4,
    },
  },
})

-- En mosaico cambiar el grosor con cada foco redimensionaría los clientes.
-- Las flotantes admiten un contorno exterior sin mover la superficie.
local border = tonumber(hl.get_config("general.border_size")) or 0
hl.window_rule({
  name = "spaces-focused-window",
  match = { focus = true, float = true, tag = "omarchy-titlebar" },
  border_size = math.max(4, border + 2),
})
