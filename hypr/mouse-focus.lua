-- El foco cambia con un clic, no al pasar el mouse, y el puntero no salta al
-- cambiar de ventana con el teclado. omarchy_spaces_options.focus_follows_mouse
-- conserva los valores de Omarchy.
local options = ...
if options.focus_follows_mouse then return end
hl.config({ input = { follow_mouse = 0 }, cursor = { no_warps = true } })
