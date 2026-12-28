-- Valores de Spaces para todos los temas y perfiles. Las preferencias
-- explícitas permiten conservar los otros diseños al actualizar.
local options = ... or {}
assert(type(options) == "table", "omarchy_spaces_options debe ser una tabla")

local function integer(name, default, maximum)
  local value = options[name]
  if value == nil then return default end
  assert(type(value) == "number" and value % 1 == 0 and value >= 0 and value <= maximum,
    ("omarchy_spaces_options.%s debe ser un entero de 0 a %d"):format(name, maximum))
  return value
end

assert(options.floating_only == nil or type(options.floating_only) == "boolean",
  "omarchy_spaces_options.floating_only debe ser true o false")
assert(options.focus_follows_mouse == nil or type(options.focus_follows_mouse) == "boolean",
  "omarchy_spaces_options.focus_follows_mouse debe ser true o false")
return {
  focus_follows_mouse = options.focus_follows_mouse == true,
  floating_only = options.floating_only ~= false,
  border_size = integer("border_size", 1, 20),
  halo_opacity = integer("halo_opacity", 9, 100),
}
