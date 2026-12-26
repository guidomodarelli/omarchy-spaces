-- La barra consulta la misma preferencia que los atajos, incluso tras una recarga.
local floating_only = ...
function omarchy_spaces_cycle_layout(monitor)
  if floating_only then return end
  if monitor and monitor ~= "" then
    hl.dispatch(hl.dsp.focus({ monitor = monitor }))
  end
  hl.exec_cmd("omarchy-hyprland-workspace-layout-toggle")
end

if not floating_only then return end

-- El atajo original también alterna el mosaico al fijar y desfijar.
o.rebind("SUPER + O", "Fijar o desfijar la ventana flotante", hl.dsp.window.pin({}))

for _, shortcut in ipairs({
  "SUPER + L", "SUPER + ALT + L", "XF86Display",
  "SUPER + T", "SUPER + J", "SUPER + CTRL + F",
}) do
  hl.unbind(shortcut)
end

-- Omarchy carga los diseños guardados después de bindings.lua. Ignorarlos sin
-- sobrescribirlos permite volver a usarlos al desactivar la preferencia.
require("default.hypr.workspace-modes")
local apply_mode = o.workspace_mode
apply_mode({ default = "floating" })
local loading = true
local function loaded() loading = false end
hl.on("config.reloaded", loaded)
hl.on("hyprland.start", loaded)

function o.workspace_mode(spec)
  if (spec.default or spec.mode) == "floating" then return apply_mode(spec) end
  -- El selector de Omarchy guarda un cambio solo si hyprctl eval lo acepta.
  if not loading then error("Spaces solo permite escritorios flotantes") end
end
