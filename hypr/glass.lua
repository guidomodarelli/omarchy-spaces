local request = ...
if request == false then return end
local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
local glass = dofile(directory .. "/glass-profile.lua")
local selected = glass.choose(request, o.software_rendering_defaults())
local profile = glass.profiles[selected]

hl.config({
  decoration = { rounding = profile.rounding, rounding_power = 2.6 },
})

if profile.passes > 0 then
  -- Excluir el velo de pantalla completa y el espacio transparente del panel.
  hl.layer_rule({
    match = { namespace = "^(omarchy-menu|omarchy-keyboard-panel|omarchy-notifications)$" },
    blur = true,
    ignore_alpha = 0.55,
  })
  hl.animation({ leaf = "windowsIn", enabled = true, speed = 3.6, bezier = "easeOutQuint", style = "popin 86%" })
  hl.animation({ leaf = "windowsOut", enabled = true, speed = 2.2, bezier = "almostLinear", style = "popin 90%" })
  -- El fundido acompaña al zoom: si terminara antes, taparía el recorrido.
  hl.animation({ leaf = "fadeIn", enabled = true, speed = 2, bezier = "almostLinear" })
  hl.animation({ leaf = "fadeOut", enabled = true, speed = 2.2, bezier = "almostLinear" })
  -- Menús y paneles se iban en una décima, sin que se notara el cierre.
  hl.animation({ leaf = "layersOut", enabled = true, speed = 1.9, bezier = "almostLinear", style = "fade" })
  hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 1.8, bezier = "almostLinear" })
  hl.animation({ leaf = "border", enabled = true, speed = 1.8, bezier = "quick" })
end

-- Los ajustes de barra y dock se cargan después de bindings.lua y restablecen
-- el desenfoque. El modo glassy también redefine la opacidad de todas las
-- ventanas. Aplicar ambas preferencias al final de cada carga.
local function apply()
  -- El escritorio flotante impone el 100 % y el modo glassy reduce la
  -- opacidad de todas las ventanas. Aplicar las excepciones en último lugar.
  o.window(".*", { opacity = "1 override 1 override 1 override" })
  local paths = require("default.hypr.paths")
  local opaque = io.open(paths.state_home .. "/omarchy/toggles/hypr/window-opaque.lua", "r")
  if opaque then
    opaque:close()
  else
    local terminal_opacity = "0.97 override 0.97 override 1 override"
    -- La opacidad por etiqueta dinámica oscilaba entre 97 y 100 %. Usar
    -- directamente los patrones de clase registrados por Omarchy.
    for _, match in ipairs(o.floating_apps.tagged.terminal or {}) do
      if match.key == "class" then
        o.window(match.pattern, { opacity = terminal_opacity })
      end
    end
    local file_opacity = "0.95 override 0.95 override 1 override"
    o.window([[(folio|org\.gnome\.Nautilus)]], { opacity = file_opacity })
    -- Al abrir Folio ya flotante, Omarchy aplica su regla de opacidad
    -- cuando agrega la etiqueta del escritorio, después de evaluar la clase.
    o.window({ class = "folio", tag = "omarchy-floating-workspace" }, { opacity = file_opacity })
    -- Con el desenfoque del escritorio, el panel de archivos parece opaco.
    o.window("folio", { no_blur = true })
  end

  -- El visor y la vista previa también pueden entregar píxeles con alfa propio.
  o.window("(omaview|folio-preview)", { force_rgbx = true })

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
