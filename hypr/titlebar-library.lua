-- Spaces y Omarchy cargan la misma biblioteca. Redirigir ambas cargas para
-- evitar dos decoraciones y volver a la original si cambió algún paquete.
local stock = "/usr/lib/omarchy-hyprland-titlebars/titlebars.so"
local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
local compiled_library = dofile(directory .. "/compiled-library.lua")
local custom = compiled_library("titlebars", "titlebars.so", { "omarchy-hyprland-titlebars", "hyprland" })

if custom then
  local load_plugin = hl.plugin.load
  hl.plugin.load = function(path, ...)
    return load_plugin(path == stock and custom or path, ...)
  end
end
