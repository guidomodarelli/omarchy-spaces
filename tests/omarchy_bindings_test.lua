-- Atajos de Omarchy que Spaces reemplaza o quita, y la consola Quake vacía.
local bound, unbound, dispatched, listeners = {}, {}, {}, {}
local console = { visible = true, is_empty = true }
local data = os.tmpname()
os.remove(data)

o = {
  bind_expressions = {},
  rebind = function(keys, _, action) bound[keys] = action end,
  window = function() end,
  shell_quote = function(text) return "'" .. text .. "'" end,
}
hl = {
  unbind = function(keys) unbound[keys] = true end,
  window_rule = function() end,
  exec_cmd = function() end,
  timer = function() end,
  plugin = { load = function() end },
  on = function(event, callback)
    listeners[event] = listeners[event] or {}
    table.insert(listeners[event], callback)
  end,
  get_workspace = function(name) return name == "special:qconsole" and console or nil end,
  get_active_workspace = function() return { id = 1 } end,
  dispatch = function(action) table.insert(dispatched, action) end,
  dsp = { workspace = { toggle_special = function(name) return "toggle " .. name end } },
}
local getenv = os.getenv
os.getenv = function(name) return name == "XDG_DATA_HOME" and data or getenv(name) end

dofile("hypr/flameshot.lua")
assert(bound["SUPER + ALT + X"] == "flameshot gui" and bound["SUPER + SHIFT + X"] == "flameshot gui",
  "Los dos atajos deben abrir la captura de Flameshot")

dofile("hypr/disable-zoom.lua")
assert(unbound["SUPER + CTRL + Z"] and unbound["SUPER + CTRL + ALT + Z"], "Deben quitarse los dos atajos de zoom")

-- Sin el complemento, los atajos de Omarchy para abrir archivos no se tocan.
dofile("hypr/folio.lua")
assert(not bound["SUPER + SHIFT + F"], "Sin el lanzador de Folio debe quedar el atajo de Omarchy")
local folder = data .. "/system-config/folio-scroll"
assert(os.execute("mkdir -p '" .. folder .. "' && touch '" .. folder .. "/folio'"))
dofile("hypr/folio.lua")
os.execute("rm -r '" .. data .. "'")
assert(bound["SUPER + SHIFT + F"]:find(folder .. "/folio", 1, true), "Con el lanzador, el atajo debe usarlo")
assert(bound["SUPER + ALT + SHIFT + F"]:find("omarchy-cmd-terminal-cwd", 1, true),
  "El segundo atajo debe abrir la carpeta de la terminal")

dofile("hypr/agent-console.lua")
local function close_layer(namespace)
  for _, callback in ipairs(listeners["layer.closed"]) do callback({ namespace = namespace }) end
end
close_layer("omarchy-notifications")
assert(#dispatched == 0, "Otras capas no deben cerrar la consola")
close_layer("omarchy-keyboard-panel")
assert(#dispatched == 1 and dispatched[1] == "toggle qconsole", "La consola vacía debe cerrarse con el selector")
console.is_empty = false
close_layer("omarchy-keyboard-panel")
console.visible, console.is_empty = false, true
close_layer("omarchy-keyboard-panel")
assert(#dispatched == 1, "Una consola ocupada u oculta no debe tocarse")

print("Atajos de Omarchy y consola vacía verificados.")
