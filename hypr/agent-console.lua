local console_name = "special:qconsole"
local toggle = hl.dsp.workspace.toggle_special("qconsole")
local request, pending
local agents = { Codex = "codex", Claude = "claude" }

local function occupied()
  local console = hl.get_workspace(console_name)
  return console and (console.visible or not console.is_empty)
end

local function active_id()
  local active = hl.get_active_workspace()
  return active and active.id
end

local function menu_visible()
  return #(hl.get_layers({ namespace = "omarchy-menu" }) or {}) > 0
end

local function launch_agent(agent, origin, show)
  if occupied() or pending then return end
  local launch = { origin = origin, show = show }
  pending = launch
  hl.exec_cmd("omarchy-agent --agent " .. agent, { workspace = console_name .. " silent" })
  hl.timer(function()
    if pending ~= launch then return end
    pending = nil
    hl.exec_cmd('notify-send "Consola" "El agente no abrió su ventana. Volvé a intentar."')
  end, { type = "oneshot", timeout = 10000 })
end

-- Omarchy escribe la selección y después marca la solicitud como terminada.
-- Leer la respuesta al cerrar la capa evita dejar procesos esperando cuando
-- otro menú sustituye al selector sin enviarle una respuesta.
local function receive()
  if not request then return end
  local done = io.open(request.path .. ".done", "r")
  if not done then return end
  done:close()
  local current = request
  request = nil
  os.remove(current.path .. ".done")
  local selection = io.open(current.path, "r")
  if not selection then return end -- Escape
  local agent = agents[selection:read("*l")]
  selection:close()
  os.remove(current.path)
  if agent then launch_agent(agent, current.origin, current.show) end
end

local function interrupt()
  if pending then pending.show = false end
  if request then
    request.show = false
    if menu_visible() then hl.exec_cmd("omarchy-menu close") end
  end
end

hl.on("window.open", function(window)
  if pending and window.workspace and window.workspace.id == pending.origin then pending.show = false end
  if not window.workspace or window.workspace.name ~= console_name then return end
  local launch = pending
  pending = nil
  if request then interrupt() end
  if launch and launch.show and active_id() == launch.origin and not window.workspace.visible then
    hl.dispatch(toggle)
  end
end)

hl.on("workspace.special_active", function(workspace)
  if pending and workspace and workspace.name ~= console_name then pending.show = false end
end)

hl.on("window.move_to_workspace", function(_, workspace)
  if workspace and workspace.name == console_name then interrupt() end
end)

hl.on("layer.opened", function(layer)
  if layer.namespace == "omarchy-spaces-overview" then interrupt() end
  if layer.namespace == "omarchy-menu" and request and not request.show then
    hl.exec_cmd("omarchy-menu close")
  end
end)

hl.on("layer.closed", function(layer)
  if layer.namespace ~= "omarchy-menu" or not request then return end
  local closing = request
  receive()
  if not request then return end
  -- La escritura de Quickshell puede terminar después de retirar la capa.
  local attempts = 0
  local timer
  timer = hl.timer(function()
    attempts = attempts + 1
    if request == closing then receive() end
    if request ~= closing or menu_visible() or attempts >= 40 then
      timer:set_enabled(false)
      if request == closing and not menu_visible() then request = nil end
    end
  end, { type = "repeat", timeout = 25 })
end)

-- Mismo contrato que omarchy-menu-select, con archivos privados de la sesión.
local summon = [[
  file="$XDG_RUNTIME_DIR/spaces-console-%s"
  payload=$(jq -cn --arg file "$file" '{mode:"select",prompt:"Elegí un agente",options:["Codex","Claude"],selectionFile:$file,doneFile:($file+".done")}')
  omarchy-shell shell summon omarchy.menu "$payload" || notify-send "Consola" "No se pudo abrir el menú de Omarchy."
]]

function o.spaces_console()
  if occupied() then
    interrupt()
    hl.dispatch(toggle)
    return
  end
  receive()
  local origin = active_id()
  if pending then
    pending.show = not (pending.show and pending.origin == origin)
    pending.origin = origin
  elseif request and menu_visible() then
    interrupt()
  else
    -- Una recarga puede dejar una respuesta de la instancia anterior.
    -- Nunca compartir su archivo, incluso con dos aperturas en el mismo segundo.
    local source = assert(io.open("/proc/sys/kernel/random/uuid", "r"))
    local serial = source:read("*l")
    source:close()
    request = { path = os.getenv("XDG_RUNTIME_DIR") .. "/spaces-console-" .. serial, origin = origin, show = true }
    hl.exec_cmd(summon:format(serial))
  end
end

o.bind_expressions[o.spaces_console] = "o.spaces_console"
o.rebind("SUPER + code:49", "Mostrar u ocultar la consola de agentes", o.spaces_console)
