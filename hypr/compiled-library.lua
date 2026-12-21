-- Cargar únicamente bibliotecas compiladas con los paquetes instalados.
-- Una actualización de Hyprland puede cambiar la ABI incluso entre revisiones.
local function installed(path)
  local file <close> = io.open(path, "r")
  return file ~= nil
end

return function(directory, library, dependencies)
  local root = (os.getenv("XDG_CACHE_HOME") or os.getenv("HOME") .. "/.cache") .. "/omarchy-spaces/" .. directory .. "/"
  local packages <close> = io.open(root .. "packages", "r")
  if not packages or not installed(root .. library) then return end
  for _, name in ipairs(dependencies) do
    local package = packages:read("*l")
    if not package or package:sub(1, #name + 1) ~= name .. " " then return end
    local version = package:sub(#name + 2)
    if not version:match("^[%w.+_%-]+$") or
        not installed("/var/lib/pacman/local/" .. name .. "-" .. version .. "/desc") then return end
  end
  return root .. library
end
