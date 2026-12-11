-- Verifica el cambio de escritorio estilo Mac (workspace-swipe.lua): qué
-- escritorio elige cada atajo y el gesto, que el cambio real espera a que el
-- QML termine de deslizarse (o al tiempo de respaldo), y que el gesto solo
-- cambia de escritorio si pasó la mitad o fue rápido.
local gestures, bindings, events, focused, layer_rules = {}, {}, {}, {}, {}
-- timer es el respaldo del cambio (el primero que se crea); timers, todos.
local timer
local timers = {}
local active_workspace = { id = 2, monitor = { name = "HDMI-A-1" } }
local monitor = { name = "HDMI-A-1" }
local last_workspace = { id = 1, monitor = { name = "HDMI-A-1" } }
local workspaces = { { id = 1, monitor = monitor }, { id = 2, monitor = monitor }, { id = 5, monitor = monitor }, { id = -98, monitor = monitor } }

-- Doble de hl.timer: guarda el callback para dispararlo a mano.
local function new_timer(callback, options)
  local created = { callback = callback, type = options.type, timeout = options.timeout, enabled = true, restarts = 0 }
  function created:set_enabled(enabled)
    if enabled then self.restarts = self.restarts + 1 end
    self.enabled = enabled
  end
  function created:fire()
    assert(self.enabled, "Un timer no debe dispararse apagado")
    self.enabled = false
    self.callback()
  end
  table.insert(timers, created)
  timer = timer or created
  return created
end

-- Los escritorios por monitor de Omarchy, con un solo monitor en el bloque 0.
o = {
  rebind = function(keys, _, callback) bindings[keys] = callback end,
  bind = function(keys, _, dispatcher) bindings[keys] = dispatcher end,
  workspaces = {
    slots = 10,
    workspace_id = function(_, slot) return slot end,
    focus = function(slot) return function() table.insert(focused, "slot " .. slot) end end,
  },
}
local handlers, commands = {}, {}
hl = {
  on = function(name, handler) handlers[name] = handler end,
  exec_cmd = function(command) table.insert(commands, command) end,
  timer = new_timer,
  gesture = function(gesture) table.insert(gestures, gesture) end,
  layer_rule = function(rule) table.insert(layer_rules, rule) end,
  get_active_workspace = function() return active_workspace end,
  get_active_monitor = function() return monitor end,
  get_workspaces = function() return workspaces end,
  get_last_workspace = function() return last_workspace end,
  get_config = function(option)
    if option == "general.border_size" then return 2 end
    return { colors = { option == "general.col.active_border" and "0xff81a1c1" or "0xaa595959" } }
  end,
  dispatch = function(dispatcher)
    if dispatcher.event then table.insert(events, dispatcher.event) return end
    table.insert(focused, "workspace " .. dispatcher.focus.workspace)
  end,
  dsp = {
    event = function(data) return { event = data } end,
    focus = function(target) return { focus = target } end,
    group = {
      prev = function() return { group = "prev" } end,
      next = function() return { group = "next" } end,
    },
  },
}

dofile("hypr/slide.lua")

local function last_event()
  local fields = {}
  for field in events[#events]:gmatch("%S+") do table.insert(fields, field) end
  assert(table.remove(fields, 1) == "omarchy-spaces-slide", "Evento con nombre inesperado: " .. events[#events])
  return fields
end

local function done(token) _G.omarchy_spaces_slide_done(token) end

assert(timer and timer.type == "oneshot" and not timer.enabled, "El respaldo debe arrancar apagado")
assert(#layer_rules == 1 and layer_rules[1].no_anim, "La capa no debe tener animación propia")

-- Super + 3: desliza del 2 al 3 y cambia de escritorio recién cuando el QML avisa.
bindings["SUPER + code:12"]()
local fields = last_event()
assert(fields[1] == "animate" and fields[3] == "2" and fields[4] == "3", "Super + 3 debe deslizar del escritorio 2 al 3")
assert(fields[5] == "#ff81a1c1" and fields[6] == "#aa595959" and fields[7] == "2", "Debe pasar los colores y el ancho del borde")
assert(#focused == 0 and timer.enabled, "El cambio debe esperar al QML, con el respaldo en marcha")
done(fields[2])
assert(focused[1] == "slot 3" and not timer.enabled, "Al terminar debe cambiar con el atajo de Omarchy")

-- Un aviso viejo o repetido no cambia nada.
done(fields[2])
assert(#focused == 1, "Un aviso repetido no debe cambiar de escritorio otra vez")

-- Si el QML no avisa, el respaldo cambia igual.
bindings["SUPER + code:10"]()
timer:fire()
assert(focused[2] == "slot 1", "Sin aviso del QML, el respaldo debe cambiar de escritorio")

-- Al escritorio actual, cambia en el acto (sin deslizamiento).
local event_count = #events
bindings["SUPER + code:11"]()
assert(#events == event_count and focused[3] == "slot 2", "Ir al escritorio actual no debe deslizar")

-- Un atajo nuevo mientras otro se desliza sigue de largo en la misma tira, sin
-- cambiar de escritorio a mitad de camino.
bindings["SUPER + code:13"]()
local chain_token = last_event()[2]
local chain_focused = #focused
bindings["SUPER + code:14"]()
fields = last_event()
assert(fields[1] == "extend" and fields[2] == chain_token and fields[3] == "5", "Debe extender la tira hasta el nuevo destino")
assert(#focused == chain_focused, "No debe cambiar de escritorio a mitad de camino")
-- Ida y vuelta rápida: cada atajo redirige la misma tira.
bindings["SUPER + code:13"]()
fields = last_event()
assert(fields[1] == "extend" and fields[3] == "4", "Volver atrás debe redirigir la misma tira")
event_count = #events
bindings["SUPER + code:13"]()
assert(#events == event_count, "Repetir el mismo destino no debe emitir nada")
done(chain_token)
assert(#focused == chain_focused + 1 and focused[#focused] == "slot 4", "Al terminar debe cambiar una sola vez, al último destino")

-- Super + Tab y Super + Shift + Tab: escritorios abiertos del monitor, con vuelta.
bindings["SUPER + TAB"]()
fields = last_event()
assert(fields[4] == "5", "Super + Tab debe ir al siguiente escritorio abierto (2 -> 5)")
done(fields[2])
assert(focused[#focused] == "workspace 5", "Super + Tab debe cambiar al escritorio calculado")
active_workspace = { id = 5, monitor = monitor }
bindings["SUPER + TAB"]()
fields = last_event()
assert(fields[4] == "1", "Super + Tab en el último debe volver al primero")
done(fields[2])
bindings["SUPER + SHIFT + TAB"]()
fields = last_event()
assert(fields[4] == "2", "Super + Shift + Tab debe ir al anterior abierto (5 -> 2)")
done(fields[2])
bindings["SUPER + CTRL + TAB"]()
fields = last_event()
assert(fields[4] == "1", "Super + Ctrl + Tab debe deslizar al escritorio anterior")
done(fields[2])
assert(focused[#focused] == "workspace previous_per_monitor", "Super + Ctrl + Tab debe cambiar como Omarchy")

-- Ctrl + Super + flechas: escritorio de al lado, sin dar la vuelta.
active_workspace = { id = 2, monitor = monitor }
bindings["SUPER + CTRL + RIGHT"]()
fields = last_event()
assert(fields[1] == "animate" and fields[3] == "2" and fields[4] == "3", "Ctrl + Super + derecha debe deslizar al siguiente")
done(fields[2])
assert(focused[#focused] == "slot 3", "Ctrl + Super + derecha debe cambiar con el atajo de Omarchy")
bindings["SUPER + CTRL + LEFT"]()
fields = last_event()
assert(fields[4] == "1", "Ctrl + Super + izquierda debe deslizar al anterior")
done(fields[2])
active_workspace = { id = 1, monitor = monitor }
local edge_events, edge_focused = #events, #focused
bindings["SUPER + CTRL + LEFT"]()
assert(#events == edge_events and #focused == edge_focused, "En el primer escritorio, Ctrl + Super + izquierda no debe hacer nada")
active_workspace = { id = 10, monitor = monitor }
bindings["SUPER + CTRL + RIGHT"]()
assert(#events == edge_events and #focused == edge_focused, "En el último escritorio, Ctrl + Super + derecha no debe hacer nada")
-- Dos flechas rápidas: la segunda cuenta desde el destino en curso (Hyprland
-- todavía muestra el de partida) y sigue de largo, no se pierde.
active_workspace = { id = 2, monitor = monitor }
bindings["SUPER + CTRL + RIGHT"]()
local arrow_token = last_event()[2]
bindings["SUPER + CTRL + RIGHT"]()
fields = last_event()
assert(fields[1] == "extend" and fields[3] == "4", "La segunda flecha rápida debe seguir hasta el escritorio 4")
bindings["SUPER + CTRL + LEFT"]()
bindings["SUPER + CTRL + LEFT"]()
bindings["SUPER + CTRL + LEFT"]()
fields = last_event()
assert(fields[1] == "extend" and fields[3] == "1", "Tres flechas a la izquierda deben volver hasta el escritorio 1")
done(arrow_token)
assert(focused[#focused] == "slot 1", "Al terminar debe cambiar al último destino")
-- Super + Tab dos veces rápido: 2 -> 5 -> 1 (con vuelta), y cambia a ese.
bindings["SUPER + TAB"]()
local tab_token = last_event()[2]
bindings["SUPER + TAB"]()
fields = last_event()
assert(fields[1] == "extend" and fields[3] == "1", "El segundo Super + Tab rápido debe contar desde el destino en curso")
done(tab_token)
assert(focused[#focused] == "workspace 1", "Super + Tab encadenado debe cambiar al último destino")

-- Las ventanas de un grupo pasan a Ctrl + Super + Alt + flechas.
assert(bindings["SUPER + CTRL + ALT + LEFT"].group == "prev" and bindings["SUPER + CTRL + ALT + RIGHT"].group == "next",
  "Moverse entre las ventanas de un grupo debe pasar a Ctrl + Super + Alt + flechas")

-- Gesto: se reemplazan los de Omarchy por uno horizontal que sigue al dedo.
local unset, swipe = {}, nil
for _, gesture in ipairs(gestures) do
  assert(gesture.fingers == 3, "Los gestos de escritorio son de tres dedos")
  if gesture.action == "unset" then unset[gesture.direction] = true else swipe = gesture end
end
assert(unset.left and unset.right and swipe.direction == "horizontal" and type(swipe.action) == "table",
  "Debe reemplazar los gestos de Omarchy por uno horizontal con callbacks")

-- Dedos a la izquierda (delta.x negativo): avanza al siguiente, como en la Mac.
active_workspace = { id = 2, monitor = monitor }
local before = #focused
swipe.action.start({ delta = { x = -30, y = 0 }, time_ms = 1000 })
fields = last_event()
assert(fields[1] == "update" and math.abs(tonumber(fields[3]) - 0.1) < 1e-6, "Los dedos a la izquierda deben avanzar")
local start_fields = {}
for field in events[#events - 1]:gmatch("%S+") do table.insert(start_fields, field) end
assert(start_fields[2] == "start" and start_fields[4] == "2" and start_fields[5] == "1" and start_fields[6] == "3",
  "El inicio debe informar el actual y sus vecinos (1 y 3)")
swipe.action.update({ delta = { x = -150, y = 0 }, time_ms = 2000 })
swipe.action.finish({ cancelled = false })
fields = last_event()
assert(fields[1] == "finish" and fields[3] == "3", "Pasada la mitad debe confirmar el siguiente")
done(fields[2])
assert(focused[#focused] == "slot 3" and #focused == before + 1, "Debe cambiar al siguiente al terminar")

-- Menos de la mitad y lento: vuelve sin cambiar.
before = #focused
swipe.action.start({ delta = { x = 30, y = 0 }, time_ms = 1000 })
swipe.action.update({ delta = { x = 30, y = 0 }, time_ms = 2000 })
swipe.action.finish({ cancelled = false })
fields = last_event()
assert(fields[1] == "finish" and fields[3] == "0" and #focused == before and not timer.enabled, "Sin pasar la mitad no debe cambiar")

-- Un movimiento corto pero rápido sí cambia, hacia el anterior.
swipe.action.start({ delta = { x = 10, y = 0 }, time_ms = 1000 })
swipe.action.update({ delta = { x = 60, y = 0 }, time_ms = 1050 })
swipe.action.finish({ cancelled = false })
fields = last_event()
assert(fields[3] == "1", "Un movimiento rápido debe confirmar el anterior")
done(fields[2])

-- Un golpe de dedo que libinput entrega de una vez (todos los paquetes con el
-- mismo tiempo, sin velocidad medible) y apenas se movió: igual cambia.
active_workspace = { id = 2, monitor = monitor }
swipe.action.start({ delta = { x = -24, y = 0 }, time_ms = 5000 })
swipe.action.update({ delta = { x = 0, y = 0 }, time_ms = 5000 })
swipe.action.finish({ cancelled = false })
fields = last_event()
assert(fields[3] == "3", "Un golpe de dedo corto debe confirmar el siguiente aunque no se mida velocidad")
done(fields[2])

-- El mismo recorrido, pero lento y sin velocidad al soltar, vuelve.
before = #focused
swipe.action.start({ delta = { x = -24, y = 0 }, time_ms = 6000 })
swipe.action.update({ delta = { x = 0, y = 0 }, time_ms = 6400 })
swipe.action.finish({ cancelled = false })
fields = last_event()
assert(fields[3] == "0" and #focused == before, "Un recorrido corto y lento no debe cambiar de escritorio")

-- En el primer escritorio no hay anterior: no cambia aunque pase la mitad.
active_workspace = { id = 1, monitor = monitor }
before = #focused
swipe.action.start({ delta = { x = 200, y = 0 }, time_ms = 1000 })
swipe.action.finish({ cancelled = false })
fields = last_event()
assert(fields[3] == "0" and #focused == before, "Sin escritorio hacia ese lado no debe cambiar")

-- Un gesto cancelado no cambia.
active_workspace = { id = 2, monitor = monitor }
swipe.action.start({ delta = { x = -250, y = 0 }, time_ms = 1000 })
swipe.action.finish({ cancelled = true })
fields = last_event()
assert(fields[3] == "0" and #focused == before, "Un gesto cancelado no debe cambiar de escritorio")

-- El deslizamiento vive en el plugin del shell: el Lua solo lanza, al arrancar
-- y al recargar, el ayudante opcional del touchpad, con flock.
assert(#commands == 0, "No debe lanzar procesos antes de arrancar: " .. table.concat(commands, " | "))
assert(handlers["hyprland.start"] and handlers["config.reloaded"] == handlers["hyprland.start"],
  "Debe arrancar el ayudante al iniciar Hyprland y al recargar la configuración")
handlers["hyprland.start"]()
assert(#commands == 1 and commands[1]:find("omarchy-spaces-slide-pinch.lock", 1, true)
  and commands[1]:find("python3 %-I '[^']*/extras/touchpad%-pinch/workspace_swipe_pinch%.py'$"),
  "Debe lanzar el ayudante del touchpad con flock: " .. table.concat(commands, " | "))

--- Pinch: swipes que libinput confundió, mandados por el servicio ----------

local pinch_call = _G.omarchy_spaces_slide_pinch
assert(type(pinch_call) == "function", "Debe exponer la función global del servicio de pinch")
local watchdog = timers[2]
assert(watchdog and watchdog.type == "oneshot" and watchdog.timeout == 1000 and not watchdog.enabled,
  "El watchdog del pinch debe ser de 1 s y arrancar apagado")

-- Pinch horizontal (los dedos a la derecha, como en la prueba real): vuelve
-- al escritorio anterior.
active_workspace = { id = 3, monitor = monitor }
before = #focused
pinch_call("start", 40, 5, 9000, false)
fields = last_event()
local start_fields = {}
for field in events[#events - 1]:gmatch("%S+") do table.insert(start_fields, field) end
assert(start_fields[2] == "start" and start_fields[4] == "3", "El pinch debe arrancar la tira desde el escritorio actual")
assert(watchdog.enabled, "El watchdog debe correr mientras dura el pinch")
local restarts = watchdog.restarts
pinch_call("update", 140, 10, 9040, false)
assert(watchdog.restarts == restarts + 1, "Cada update del pinch debe reiniciar el watchdog")
pinch_call("finish", 0, 0, 9060, false)
assert(not watchdog.enabled, "Al terminar el pinch el watchdog se apaga")
fields = last_event()
assert(fields[1] == "finish" and fields[3] == "2", "Un pinch horizontal debe cambiar al escritorio anterior")
done(fields[2])
assert(#focused == before + 1 and focused[#focused] == "slot 2", "Debe cambiar al escritorio anterior")

-- Pinch hacia el otro lado: siguiente.
active_workspace = { id = 3, monitor = monitor }
pinch_call("start", -60, 3, 9500, false)
pinch_call("update", -200, -6, 9550, false)
pinch_call("finish", 0, 0, 9570, false)
fields = last_event()
assert(fields[3] == "4", "Un pinch con los dedos a la izquierda debe ir al siguiente")
done(fields[2])

-- Un pellizco de verdad (sobre todo vertical) no cambia de escritorio.
active_workspace = { id = 3, monitor = monitor }
before = #focused
pinch_call("start", 20, 80, 10000, false)
pinch_call("update", 10, 120, 10040, false)
pinch_call("finish", 0, 0, 10060, false)
fields = last_event()
assert(fields[3] == "0" and #focused == before, "Un pellizco vertical no debe cambiar de escritorio")

-- Un pinch cancelado por libinput no cambia.
pinch_call("start", 100, 0, 11000, false)
pinch_call("update", 200, 0, 11040, false)
pinch_call("finish", 0, 0, 11060, true)
fields = last_event()
assert(fields[3] == "0" and #focused == before, "Un pinch cancelado no debe cambiar de escritorio")

-- Arbitraje: si Hyprland ya sigue el gesto como swipe, el pinch del servicio
-- (el mismo gesto, clasificado distinto) se descarta y no lo toca.
active_workspace = { id = 3, monitor = monitor }
swipe.action.start({ delta = { x = -30, y = 0 }, time_ms = 12000 })
local swipe_token = last_event()[2]
local events_before_pinch = #events
pinch_call("start", 200, 0, 12001, false)
pinch_call("update", 200, 0, 12010, false)
pinch_call("finish", 0, 0, 12020, false)
assert(#events == events_before_pinch, "Con un swipe de Hyprland en curso, el pinch no debe emitir nada")
assert(not watchdog.enabled, "Un pinch descartado no debe dejar el watchdog andando")
swipe.action.update({ delta = { x = -150, y = 0 }, time_ms = 12100 })
swipe.action.finish({ cancelled = false, time_ms = 12120 })
fields = last_event()
assert(fields[1] == "finish" and fields[2] == swipe_token and fields[3] == "4", "El swipe de Hyprland debe terminar normal")
done(fields[2])

-- Y al revés: un swipe de Hyprland que llega en medio de un pinch lo reemplaza,
-- y el final tardío del pinch se ignora.
active_workspace = { id = 3, monitor = monitor }
pinch_call("start", 30, 0, 13000, false)
swipe.action.start({ delta = { x = -30, y = 0 }, time_ms = 13010 })
local takeover_token = last_event()[2]
events_before_pinch = #events
pinch_call("update", 300, 0, 13020, false)
pinch_call("finish", 0, 0, 13030, false)
assert(#events == events_before_pinch, "El pinch reemplazado no debe emitir nada más")
swipe.action.update({ delta = { x = -150, y = 0 }, time_ms = 13100 })
swipe.action.finish({ cancelled = false, time_ms = 13120 })
fields = last_event()
assert(fields[2] == takeover_token and fields[3] == "4", "Debe ganar el swipe de Hyprland")
done(fields[2])

-- Si el servicio deja de mandar el pinch a medio camino, el watchdog lo
-- cancela y la capa se va.
active_workspace = { id = 3, monitor = monitor }
before = #focused
pinch_call("start", 200, 0, 14000, false)
pinch_call("update", 200, 0, 14040, false)
watchdog:fire()
fields = last_event()
assert(fields[1] == "finish" and fields[3] == "0" and #focused == before, "El watchdog debe cancelar el pinch abandonado")
events_before_pinch = #events
pinch_call("finish", 0, 0, 14900, false)
assert(#events == events_before_pinch, "Un finish tardío después del watchdog no debe emitir nada")

-- Fases desconocidas, finales sin inicio y argumentos raros no rompen nada.
events_before_pinch = #events
pinch_call("bogus", 1, 2, 3, false)
pinch_call("update", 10, 0, 15000, false)
pinch_call("finish", 0, 0, 15010, false)
assert(#events == events_before_pinch, "Sin un pinch en curso no debe emitir nada")
pinch_call("start", "no-es-numero", nil, nil, nil)
pinch_call("finish", 0, 0, nil, false)
fields = last_event()
assert(fields[1] == "finish" and fields[3] == "0", "Argumentos inválidos deben tratarse como movimiento nulo")

-- Con la vista de escritorios abierta, el cambio lo dibuja ella: los atajos y el
-- gesto le mandan su propio evento y no la capa de deslizamiento.
local function last_overview_event()
  local event_fields = {}
  for field in events[#events]:gmatch("%S+") do table.insert(event_fields, field) end
  assert(table.remove(event_fields, 1) == "omarchy-spaces-overview-switch",
    "Con la vista abierta debe avisarle a ella: " .. events[#events])
  return event_fields
end
_G.omarchy_spaces_overview_visible = true
active_workspace = { id = 2, monitor = monitor }
before = #focused
bindings["SUPER + CTRL + RIGHT"]()
fields = last_overview_event()
assert(fields[2] == "2" and fields[3] == "3", "Ctrl + Super + derecha debe pedirle a la vista ir del 2 al 3")
assert(#focused == before, "El cambio debe esperar a que la vista tenga lista la foto")
done(fields[1])
assert(focused[#focused] == "slot 3", "Al avisar la vista, debe cambiar al siguiente")
-- Dos flechas rápidas: la segunda termina la primera y cuenta desde su destino.
bindings["SUPER + CTRL + RIGHT"]()
local first = last_overview_event()
bindings["SUPER + CTRL + RIGHT"]()
fields = last_overview_event()
assert(focused[#focused] == "slot 3" and fields[3] == "4", "La segunda flecha debe contar desde el destino de la primera")
assert(first[1] ~= fields[1], "Cada cambio lleva su propio token")
done(fields[1])
assert(focused[#focused] == "slot 4", "Debe terminar en el 4")
-- Sin aviso de la vista, el respaldo cambia igual.
active_workspace = { id = 4, monitor = monitor }
bindings["SUPER + CTRL + LEFT"]()
timer:fire()
assert(focused[#focused] == "slot 3", "Sin aviso de la vista, el respaldo debe cambiar")
-- El gesto lateral no dibuja la capa y, al soltar pasada la mitad, le pide el
-- cambio a la vista.
active_workspace = { id = 2, monitor = monitor }
local events_before = #events
swipe.action.start({ delta = { x = -30, y = 0 }, time_ms = 50000 })
swipe.action.update({ delta = { x = -150, y = 0 }, time_ms = 51000 })
assert(#events == events_before, "Con la vista abierta el gesto no debe dibujar la capa")
swipe.action.finish({ cancelled = false })
fields = last_overview_event()
assert(fields[3] == "3", "El gesto debe pedirle a la vista ir al siguiente")
done(fields[1])
assert(focused[#focused] == "slot 3", "El gesto debe cambiar al siguiente")
_G.omarchy_spaces_overview_visible = false

print("Cambio de escritorio estilo Mac verificado: atajos, gesto, pinch, confirmación, respaldo y vista de escritorios.")
