-- Spaces y Omarchy cargan la misma biblioteca. Redirigir ambas cargas para
-- evitar dos decoraciones y volver a la original si cambió algún paquete.
local stock = "/usr/lib/omarchy-hyprland-titlebars/titlebars.so"
local cache = (os.getenv("XDG_CACHE_HOME") or os.getenv("HOME") .. "/.cache") .. "/omarchy-spaces/titlebars/"
local function installed(path)
  local file = io.open(path, "r")
  if not file then return false end
  file:close()
  return true
end

local function compatible()
  if not installed(cache .. "packages") or not installed(cache .. "titlebars.so") then return false end
  local packages <close> = io.open(cache .. "packages", "r")
  for _, name in ipairs({ "omarchy-hyprland-titlebars", "hyprland" }) do
    local package = packages:read("*l")
    if not package or package:sub(1, #name + 1) ~= name .. " " then return false end
    local version = package:sub(#name + 2)
    if not version:match("^[%w.+_%-]+$") or
        not installed("/var/lib/pacman/local/" .. name .. "-" .. version .. "/desc") then return false end
  end
  return true
end

if compatible() then
  local load_plugin = hl.plugin.load
  hl.plugin.load = function(path, ...)
    return load_plugin(path == stock and cache .. "titlebars.so" or path, ...)
  end
end
