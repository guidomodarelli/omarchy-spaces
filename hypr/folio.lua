-- Mismos accesos que Omarchy, solo si extras/folio/install.sh dejó el lanzador.
-- La carpeta conserva el nombre de system-config, que lo instalaba antes: los
-- lanzadores y el servicio D-Bus ya creados apuntan ahí.
local data = os.getenv("XDG_DATA_HOME")
if not data or data == "" then data = os.getenv("HOME") .. "/.local/share" end
local launcher = data .. "/system-config/folio-scroll/folio"
local file = io.open(launcher, "r")
if file then
  file:close()
  local command = "setsid uwsm-app -- '" .. launcher:gsub("'", "'\\''") .. "'"
  o.rebind("SUPER + SHIFT + F", "Abrir Archivos", command)
  o.rebind("SUPER + ALT + SHIFT + F", "Abrir Archivos en la carpeta de la terminal",
    command .. ' "$(omarchy-cmd-terminal-cwd)"')
end
