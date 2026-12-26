local options = ...
-- La geometría de ajuste y la previsualización reservan el mismo espacio.
o.spaces_focus_border = options.border_size
-- El grosor general también alcanza a las ventanas inactivas y en mosaico.
-- Mantener la zona invisible de redimensionado que configura Omarchy.
if options.border_size <= 1 then hl.config({ general = { border_size = options.border_size } }) end
-- La etiqueta del escritorio ya está presente cuando Omarchy vuelve a
-- calcular la etiqueta de la barra de título durante un cambio de tema.
for _, tag in ipairs({ "omarchy-titlebar", "omarchy-floating-workspace" }) do
  hl.window_rule({
    name = "spaces-focused-" .. tag,
    match = { focus = true, float = true, tag = tag },
    border_size = options.border_size,
  })
end

-- El borde activo de Omarchy usa el acento del tema. Aclararlo como en
-- WindowPreview y dejar que el compositor siga el foco, incluso con el mouse.
local gradient = hl.get_config("general.col.active_border")
local accent = gradient and gradient.colors and gradient.colors[1]
if type(accent) == "number" then accent = string.format("0x%08X", accent) end
local rgb = type(accent) == "string" and accent:match("^0[xX]%x%x(%x%x%x%x%x%x)$")
if not rgb then return end

local alpha = string.format("%02x", math.floor(options.halo_opacity * 255 / 100 + 0.5))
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
      color = "rgba(" .. highlight .. alpha .. ")",
      color_inactive = "rgba(00000035)",
      range = 26,
      render_power = 3,
    },
  },
})
