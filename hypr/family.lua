-- Compartir el perfil de la barra sin volver a leerlo en cada pulsación.
local file = io.open(os.getenv("HOME") .. "/.config/omarchy/shell.json", "r")
if not file then return false end
local settings = file:read("*a")
file:close()
return settings:match('"spacesFamily"%s*:%s*true') ~= nil,
  settings:match('"id"%s*:%s*"gmodarelli%.spaces"') ~= nil
