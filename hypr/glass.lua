local request = ...
if request == false then return end
local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
local glass = dofile(directory .. "/glass-profile.lua")
local selected = glass.choose(request, o.software_rendering_defaults())
local profile = glass.profiles[selected]

hl.config({
  decoration = { rounding = profile.rounding, rounding_power = 2.6 },
  general = { col = { inactive_border = "rgba(becfe337)" } },
})

if profile.passes > 0 then
  -- Excluir el velo de pantalla completa y el espacio transparente del panel.
  hl.layer_rule({
    match = { namespace = "^(omarchy-menu|omarchy-keyboard-panel|omarchy-notifications)$" },
    blur = true,
    ignore_alpha = 0.35,
  })
  hl.animation({ leaf = "windowsIn", enabled = true, speed = 2.3, bezier = "easeOutQuint", style = "popin 95%" })
  hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.3, bezier = "almostLinear", style = "popin 97%" })
  hl.animation({ leaf = "border", enabled = true, speed = 1.8, bezier = "quick" })
end

-- Los ajustes de barra y dock se cargan después de bindings.lua y restablecen
-- el desenfoque. Aplicar el presupuesto una sola vez al final de cada carga.
local function apply()
  local enabled = profile.passes > 0 and hl.get_config("animations.enabled")
  hl.config({
    decoration = {
      blur = enabled and {
        enabled = true, size = profile.size, passes = profile.passes,
        new_optimizations = true, noise = 0.01, vibrancy = 0.35,
      } or { enabled = false },
      shadow = enabled and { range = profile.shadow } or { enabled = false },
    },
  })
end
hl.on("hyprland.start", apply)
hl.on("config.reloaded", apply)
