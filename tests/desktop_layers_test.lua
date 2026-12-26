local panel_open = dofile("hypr/desktop-layers.lua")
local layers = {}
for _, name in ipairs({ "bar", "bar-mist", "background", "dock", "notifications", "spaces-divider" }) do
  table.insert(layers, { namespace = "omarchy-" .. name, mapped = true })
end
assert(not panel_open(layers), "El degradado de la barra no debe bloquear el botón verde")
local menu = { namespace = "omarchy-keyboard-panel", mapped = true }
table.insert(layers, menu)
assert(panel_open(layers), "El menú abierto debe impedir otra superposición")
menu.mapped = false
assert(not panel_open(layers), "Al cerrar el panel se recupera el selector")
