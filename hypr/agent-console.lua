local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
local selector = "omarchy-launch-tui --app-id=org.omarchy.agent --title=Agentes bash "
  .. o.shell_quote(directory .. "/choose-agent.sh")
local console_name = "special:qconsole"
local toggle = hl.dsp.workspace.toggle_special("qconsole")
local pending

-- Conservar el radio del tema en la base. Si cambia la ABI, Quake sigue
-- funcionando con la decoración normal hasta recompilar la extensión.
local compiled_library = dofile(directory .. "/compiled-library.lua")
local corners = compiled_library("quake", "corners.so", { "hyprland", "hyprutils" })
if corners then hl.plugin.load(corners) end

-- Abrir la terminal directamente en Quake. Crear el escritorio vacío antes
-- de tiempo haría que Omarchy lanzara también su agente predeterminado.
local function open_terminal(origin)
  local launch = { origin = origin, show = true }
  pending = launch
  hl.exec_cmd(selector, { workspace = console_name .. " silent" })
  hl.timer(function()
    if pending ~= launch then return end
    pending = nil
    hl.exec_cmd('notify-send "Consola" "No se pudo abrir la terminal de Quake. Volvé a intentar."')
  end, { type = "oneshot", timeout = 10000 })
end

local function active_id()
  local active = hl.get_active_workspace()
  return active and active.id
end

hl.on("window.open", function(window)
  if pending and window.workspace and window.workspace.id == pending.origin then pending.show = false end
  if not window.workspace or window.workspace.name ~= console_name then return end
  local launch = pending
  -- El escritorio flotante puede aplicar su tamaño antes de que la terminal
  -- llegue a Quake. Solo el mosaico respeta los márgenes del panel superior.
  if launch and window.floating then
    hl.dispatch(hl.dsp.window.float({ window = window, action = "off" }))
  end
  pending = nil
  if launch and launch.show and active_id() == launch.origin and not window.workspace.visible then
    hl.dispatch(toggle)
  end
end)

-- Si el usuario ya eligió otra ventana, completar el arranque en segundo plano.
hl.on("window.active", function(window)
  if pending and window and window.workspace and window.workspace.name ~= console_name then
    pending.show = false
  end
end)

-- Salir y volver al escritorio original tampoco recupera la intención anterior.
hl.on("workspace.active", function(workspace)
  if pending and workspace and workspace.id ~= pending.origin then pending.show = false end
end)

hl.on("workspace.special_active", function(workspace)
  if pending and workspace and workspace.name ~= console_name then pending.show = false end
end)

hl.on("layer.opened", function(layer)
  if pending and layer.namespace == "omarchy-spaces-overview" then pending.show = false end
end)

-- Omarchy también puede abrir la consola vacía, con su selector de agentes. Si
-- el panel se cierra sin elegir uno, el oscurecido de la consola taparía el
-- escritorio: cerrarla junto con el panel.
hl.on("layer.closed", function(layer)
  if not layer or layer.namespace ~= "omarchy-keyboard-panel" then return end
  local console = hl.get_workspace(console_name)
  if console and console.visible and console.is_empty then hl.dispatch(toggle) end
end)

function o.spaces_console()
  local console = hl.get_workspace(console_name)
  if console and (console.visible or not console.is_empty) then
    hl.dispatch(toggle)
  elseif pending then
    local origin = active_id()
    pending.show = not (pending.show and pending.origin == origin)
    pending.origin = origin
  else
    open_terminal(active_id())
  end
end

o.bind_expressions[o.spaces_console] = "o.spaces_console"
o.rebind("SUPER + code:49", "Mostrar u ocultar la consola de agentes", o.spaces_console)
