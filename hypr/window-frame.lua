-- Los degradados de Hyprland se representan por su primer color en QML.
local function border_color(option)
  local gradient = hl.get_config(option)
  local color = type(gradient) == "table" and gradient.colors and gradient.colors[1]
  if type(color) == "number" then color = string.format("0x%08X", color) end
  if type(color) ~= "string" then return "#00000000" end
  return (color:gsub("^0[xX]", "#"))
end

-- Convertir los colores de Hyprland (0xAARRGGBB) al formato de QML (#AARRGGBB).
local function plain_color(option)
  local ok, color = pcall(hl.get_config, option)
  if not ok then return "#00000000" end
  if type(color) == "number" then return string.format("#%08X", color) end
  if type(color) == "string" then return (color:gsub("^0[xX]", "#")) end
  return "#00000000"
end

-- Sin el plugin o con las barras desactivadas queda solo la superficie de la aplicación.
local function titlebar_height()
  if not (hl.plugin and hl.plugin.hyprbars) or hl.get_config("plugin.hyprbars.enabled") == false then return 0 end
  local ok, height = pcall(hl.get_config, "plugin.hyprbars.bar_height")
  return ok and tonumber(height) or 0
end

-- Los primeros cinco campos también se usan en el desplazamiento de escritorios.
return function()
  local height = titlebar_height()
  return border_color("general.col.active_border"), border_color("general.col.inactive_border"),
    tonumber(hl.get_config("general.border_size")) or 0, plain_color("plugin.hyprbars.bar_color"), height,
    tonumber(hl.get_config("decoration.rounding")) or 0, plain_color("plugin.hyprbars.col.text"),
    height > 0 and hl.get_config("plugin.hyprbars.workspace_tag") or "omarchy-titlebar"
end
