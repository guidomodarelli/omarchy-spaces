local console_name = "special:qconsole"
local toggle = hl.dsp.workspace.toggle_special("qconsole")
local request, pending
local serial = os.time() * 1000

-- El menú nativo puede ser sustituido por otro sin avisar al solicitante.
-- Cada apertura tiene su propia respuesta y nunca bloquea la siguiente.
local choose = [[
  choice=$(timeout 5m omarchy-menu-select "Elegí un agente" Codex Claude) || {
    case $? in
      1|124) exit 0 ;;
      *) notify-send "Consola" "No se pudo abrir el menú de Omarchy."; exit 1 ;;
    esac
  }
  case "$choice" in
    Codex) agent=codex ;;
    Claude) agent=claude ;;
    *) exit 0 ;;
  esac
  hyprctl dispatch "o.spaces_agent(%d, '$agent')"
]]

local function occupied()
  local console = hl.get_workspace(console_name)
  return console and (console.visible or not console.is_empty)
end

local function interrupt()
  if pending then pending.show = false end
  if request then
    request = nil
    hl.exec_cmd("omarchy-menu close")
  end
end

-- Esperar a la ventana, no al retorno del comando que inicia la terminal.
-- Si el usuario cambió de escritorio, dejar la sesión lista pero oculta.
hl.on("window.open", function(window)
  if not window.workspace or window.workspace.name ~= console_name then return end
  local launch = pending
  pending = nil
  if request then interrupt() end
  local active = hl.get_active_workspace()
  if launch and launch.show and active and active.id == launch.origin and not window.workspace.visible then
    hl.dispatch(toggle)
  end
end)

hl.on("window.move_to_workspace", function(_, workspace)
  if workspace and workspace.name == console_name then interrupt() end
end)

hl.on("layer.opened", function(layer)
  if layer.namespace == "omarchy-spaces-overview" then interrupt() end
end)

hl.on("layer.closed", function(layer)
  if layer.namespace ~= "omarchy-menu" or not request then return end
  -- Dar tiempo a que el menú entregue la respuesta tras retirar la capa.
  local closing = request
  hl.timer(function()
    if request == closing then request = nil end
  end, { type = "oneshot", timeout = 1000 })
end)

function o.spaces_agent(id, agent)
  return function()
    if request ~= id or (agent ~= "codex" and agent ~= "claude") then return end
    request = nil
    local active = hl.get_active_workspace()
    if occupied() or pending or not active then return end
    local launch = { origin = active.id, show = true }
    pending = launch
    hl.exec_cmd("omarchy-agent --agent " .. agent, { workspace = console_name .. " silent" })
    hl.timer(function()
      if pending ~= launch then return end
      pending = nil
      hl.exec_cmd('notify-send "Consola" "El agente no abrió su ventana. Volvé a intentar."')
    end, { type = "oneshot", timeout = 10000 })
  end
end

function o.spaces_console()
  if occupied() then
    interrupt()
    hl.dispatch(toggle)
  elseif pending then
    pending.show = not pending.show
    local active = hl.get_active_workspace()
    if active then pending.origin = active.id end
  else
    serial = serial + 1
    request = serial
    hl.exec_cmd(choose:format(serial))
  end
end

o.bind_expressions[o.spaces_console] = "o.spaces_console"
o.rebind("SUPER + code:49", "Mostrar u ocultar la consola de agentes", o.spaces_console)
