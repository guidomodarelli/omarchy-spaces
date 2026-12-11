local bindings, submap_bindings, commands = {}, {}, {}
local current_submap = "default"
local release_requests = {}
local unbound = {}
local cycle_bindings = {}
local defining_submap
local hold_timer
local gestures = {}
local swipe_events = {}
local menu_requests = 0
-- Capas del selector que devuelve hl.get_layers: vacía es la grilla cerrada.
local overview_layers = {}

-- Doble de hl.timer: guarda el estado y el callback para dispararlo a mano.
local function new_timer(callback, options)
  hold_timer = { callback = callback, timeout = options.timeout, type = options.type, enabled = true, next_timeout = options.timeout }
  function hold_timer:set_enabled(enabled)
    self.enabled = enabled
    if enabled then self.next_timeout = self.timeout end
  end
  function hold_timer:set_timeout(timeout) self.next_timeout = timeout end
  function hold_timer:fire()
    assert(self.enabled, "El timer de mantener Tab no debe dispararse apagado")
    self.callback()
  end
  return hold_timer
end

-- Los atajos de soltar se guardan aparte: Alt + Tab tiene uno para apretar
-- y otro para soltar.
local function bind(key, _, callback, options)
  local name = options and options.release and key .. " (release)" or key
  bindings[name] = { callback = callback, options = options }
  table.insert(cycle_bindings, { key = key, dispatcher = callback })
end

o = { bind = bind, rebind = bind }
hl = {
  on = function() end,
  exec_cmd = function(command) table.insert(commands, command) end,
  get_current_submap = function() return current_submap end,
  unbind = function(key) unbound[key] = true end,
  timer = new_timer,
  gesture = function(gesture) table.insert(gestures, gesture) end,
  get_layers = function(filter)
    assert(filter and filter.namespace == "omarchy-spaces-overview", "Debe buscar solo la capa del selector")
    return overview_layers
  end,
  dispatch = function(dispatcher)
    if dispatcher.event and dispatcher.event:find("^omarchy%-spaces%-switcher ") then
      table.insert(commands, dispatcher.event)
      return
    end
    if dispatcher.event then
      table.insert(swipe_events, dispatcher.event)
      return
    end
    if dispatcher.global == "omarchy:menu.root" then
      menu_requests = menu_requests + 1
      return
    end
    if dispatcher.global then
      table.insert(release_requests, dispatcher.global)
      return
    end
    current_submap = dispatcher.submap == "reset" and "default" or dispatcher.submap
  end,
  dsp = {
    submap = function(name) return { submap = name } end,
    global = function(name) return { global = name } end,
    event = function(data) return { event = data } end,
    window = {
      cycle_next = function(options) return { cycle_next = not options or options.next ~= false } end,
      bring_to_top = function() return { bring_to_top = true } end,
      alter_zorder = function(options) return { alter_zorder = options.mode } end,
    },
  },
  define_submap = function(name, define)
    defining_submap = name
    define()
    defining_submap = nil
  end,
  bind = function(key, callback, options)
    assert(defining_submap, "hl.bind solo debe usarse dentro del submap del selector")
    submap_bindings[key] = { submap = defining_submap, callback = callback, options = options }
  end,
}

-- El selector carga workspace-desktops.lua, que lee su archivo de estado: con
-- un XDG_STATE_HOME temporal el test no lee ni escribe el de la sesión.
local state_home = os.tmpname()
os.remove(state_home)
local real_getenv = os.getenv
os.getenv = function(name)
  if name == "XDG_STATE_HOME" then return state_home end
  return real_getenv(name)
end
hl.workspace_rule = function() end

dofile("hypr/overview.lua")
os.getenv = real_getenv

-- Ctrl + Super + flecha arriba abre la grilla con la barra de escritorios
-- (missionControl del QML), arrancando el selector si no estaba corriendo.
assert(bindings["SUPER + CTRL + UP"], "Ctrl + Super + flecha arriba debe abrir la vista de escritorios")
bindings["SUPER + CTRL + UP"].callback()
assert(commands[#commands] == "omarchy-spaces-switcher mission-control",
  "Ctrl + Super + flecha arriba debe pedirle mission-control al plugin: " .. tostring(commands[#commands]))
assert(type(_G.omarchy_spaces_desktop_add) == "function" and type(_G.omarchy_spaces_desktop_remove) == "function",
  "El selector debe cargar las funciones para agregar y quitar escritorios")
for index = #commands, 1, -1 do commands[index] = nil end

local function gesture(index)
  local serial, id, steps, finish = commands[index]:match("gesture (%d+) (%d+) (%-?%d+) (%a+)")
  assert(serial and id and steps and finish)
  return tonumber(serial), id, tonumber(steps), finish
end

assert(hold_timer and hold_timer.type == "repeat" and not hold_timer.enabled, "El timer de mantener Tab debe arrancar apagado")

-- El Alt + Tab de Omarchy pasa a Alt + Escape y Alt + Shift + Tab a Alt +
-- Shift + Escape, como en Windows.
local function dispatchers_of(key)
  local found = {}
  for _, binding in ipairs(cycle_bindings) do
    if binding.key == key then table.insert(found, binding.dispatcher) end
  end
  return found
end
local next_window = dispatchers_of("ALT + ESCAPE")
assert(#next_window == 2 and next_window[1].cycle_next == true and next_window[2].bring_to_top, "Alt + Escape debe pasar a la siguiente ventana y traerla al frente")
local previous_window = dispatchers_of("ALT + SHIFT + ESCAPE")
assert(#previous_window == 2 and previous_window[1].alter_zorder == "bottom" and previous_window[2].cycle_next == false, "Alt + Shift + Escape debe volver a la ventana anterior")
for _, key in ipairs({ "SUPER + TAB", "SUPER + grave" }) do
  assert(not bindings[key], key .. " debe quedar para Omarchy")
end

-- Alt no usa un atajo de soltar: Hyprland no lo dispara si Tab sigue
-- apretado al soltar Alt. Apretar Alt pide que Hyprland vuelva a llamar al
-- mismo atajo al soltarlo (hl.dsp.global), y esa segunda llamada confirma.
local function alt_binding(key)
  local binding = bindings["ALT + " .. key]
  assert(binding and not binding.options.release, "Alt debe ser un atajo de apretar, no de soltar")
  assert(binding.options.submap_universal and binding.options.non_consuming, "Alt no debe quitarle la tecla a otros atajos")
  return binding
end
local function press_alt(key)
  local requests = #release_requests
  alt_binding(key or "Alt_L").callback()
  assert(#release_requests == requests + 1, "Apretar Alt debe pedir el aviso de su suelta")
end
local function release_alt(key)
  local requests = #release_requests
  alt_binding(key or "Alt_L").callback()
  assert(#release_requests == requests, "Soltar Alt no debe pedir otro aviso")
end

assert(bindings["ALT + TAB (release)"].options.submap_universal, "Soltar Tab debe cortar la repetición en cualquier submap")
press_alt()
release_alt()
assert(#commands == 0, "Apretar y soltar Alt sin Tab no debe abrir el selector")

-- En el submap del selector no existen atajos del mouse.
local overview_submap = submap_bindings["ALT + TAB"].submap
for key in pairs(submap_bindings) do assert(not key:find("mouse"), key) end

press_alt()
press_alt("Alt_R")
bindings["ALT + TAB"].callback()
assert(current_submap == overview_submap, "El primer Alt + Tab debe entrar al submap del selector")
submap_bindings["ALT + TAB"].callback()
-- Alt se suelta antes que Tab, como al soltar las dos a la vez: igual confirma.
release_alt()
assert(current_submap == "default", "Soltar Alt debe volver al submap de siempre")
bindings["ALT + TAB (release)"].callback()
release_alt("Alt_R")
assert(#commands == 3)

local first_serial, first_id, first_steps, first_finish = gesture(1)
local second_serial, second_id, second_steps, second_finish = gesture(2)
local last_serial, last_id, last_steps, last_finish = gesture(3)
assert(first_serial < second_serial and second_serial < last_serial)
assert(first_id == second_id and second_id == last_id)
assert(first_steps == 1 and second_steps == 2 and last_steps == 2)
assert(first_finish == "false" and second_finish == "false" and last_finish == "true")

-- Después de elegir con un clic, Hyprland puede no disparar el atajo de soltar
-- Alt: el selector sale solo del submap y el próximo Alt + Tab empieza un
-- gesto nuevo, en lugar de seguir el que el clic canceló.
press_alt()
bindings["ALT + TAB"].callback()
local _, clicked_id = gesture(4)
current_submap = "default"
bindings["ALT + TAB"].callback()
local _, next_id, next_steps, next_finish = gesture(5)
assert(next_id ~= clicked_id, "Un Alt + Tab después del clic debe empezar un gesto nuevo")
assert(next_steps == 1 and next_finish == "false")
assert(current_submap == overview_submap)

release_alt()

-- Mantener Tab: espera hold_delay_ms, avanza una ventana por tick y se corta
-- al soltar Tab o Alt.
local before_hold = #commands
press_alt()
bindings["ALT + TAB"].callback()
assert(hold_timer.enabled and hold_timer.next_timeout == 400, "Mantener Tab debe esperar 400 ms antes de repetir")
local _, hold_id = gesture(before_hold + 1)
hold_timer:fire()
assert(hold_timer.next_timeout == 300, "Después de la espera debe avanzar cada 300 ms")
hold_timer:fire()
local _, held_id, held_steps = gesture(before_hold + 3)
assert(held_id == hold_id and held_steps == 3, "Cada tick debe avanzar una ventana del mismo gesto")
bindings["ALT + TAB (release)"].callback()
assert(not hold_timer.enabled, "Soltar Tab debe cortar la repetición")
bindings["ALT + TAB"].callback()
assert(hold_timer.enabled and hold_timer.next_timeout == 400, "Volver a apretar Tab debe esperar de nuevo antes de repetir")
release_alt()
assert(not hold_timer.enabled, "Soltar Alt debe cortar la repetición")
local _, _, final_steps, final_finish = gesture(#commands)
assert(final_steps == 4 and final_finish == "true", "Soltar Alt debe confirmar la ventana a la que llegó la repetición")

-- Los dos modos viajan al selector: Alt + Tab abre la grilla y Alt + `
-- muestra una ventana a la vez. Cambiar de modo empieza un gesto nuevo.
local function mode_of(index) return commands[index]:match("gesture %d+ %d+ %-?%d+ %a+ (%a+)") end
assert(mode_of(1) == "grid", "Alt + Tab debe abrir la grilla")
assert(submap_bindings["ALT + grave"], "Alt + ` debe seguir recorriendo dentro del submap")
assert(bindings["ALT + grave (release)"].options.submap_universal, "Soltar ` debe cortar la repetición en cualquier submap")
press_alt()
bindings["ALT + TAB"].callback()
local _, grid_id = gesture(#commands)
bindings["ALT + grave"].callback()
local _, single_id, single_steps = gesture(#commands)
assert(mode_of(#commands) == "single", "Alt + ` debe mostrar una ventana a la vez")
assert(single_id ~= grid_id and single_steps == 1, "Cambiar de modo debe empezar un gesto nuevo")
submap_bindings["ALT + grave"].callback()
local _, same_id, same_steps = gesture(#commands)
assert(same_id == single_id and same_steps == 2, "Alt + ` dentro del submap debe seguir el mismo gesto")
bindings["ALT + grave (release)"].callback()
release_alt()
local _, _, _, single_finish = gesture(#commands)
assert(single_finish == "true" and mode_of(#commands) == "single", "Soltar Alt debe confirmar en el modo single")

-- Alt + Shift + Tab recorre la grilla al revés: el primero ya va a la ventana
-- anterior, sigue el mismo gesto que Alt + Tab y mantenerlo repite hacia atrás.
assert(submap_bindings["ALT + SHIFT + TAB"], "Alt + Shift + Tab debe seguir recorriendo dentro del submap")
press_alt()
bindings["ALT + SHIFT + TAB"].callback()
local _, back_id, back_steps = gesture(#commands)
assert(back_steps == -1 and mode_of(#commands) == "grid", "Alt + Shift + Tab debe abrir la grilla en la ventana anterior")
hold_timer:fire()
local _, held_back_id, held_back_steps = gesture(#commands)
assert(held_back_id == back_id and held_back_steps == -2, "Mantener Alt + Shift + Tab debe seguir hacia atrás")
bindings["ALT + TAB (release)"].callback()
submap_bindings["ALT + TAB"].callback()
submap_bindings["ALT + TAB"].callback()
local _, mixed_id, mixed_steps = gesture(#commands)
assert(mixed_id == back_id and mixed_steps == 0, "Tab y Shift + Tab deben mover el mismo gesto")
release_alt()
local _, _, home_steps, home_finish = gesture(#commands)
assert(home_steps == 0 and home_finish == "true", "Volver a la ventana del principio también debe confirmarse al soltar Alt")

print("Modos grid y single, submap del selector, repetición al mantener Tab y confirmación al soltar Alt (también antes que Tab) verificados, también hacia atrás con Alt + Shift + Tab.")

-- Tres dedos: se quitan los gestos de Omarchy de arriba (consola Quake) y de
-- abajo (menú) y se registran los del selector.
local registered = {}
for index, gesture in ipairs(gestures) do
  assert(gesture.fingers == 3, "Los gestos del selector son de tres dedos")
  if gesture.action == "unset" then
    assert(not registered[gesture.direction], "El gesto de Omarchy debe quitarse antes de registrar el nuevo")
  else
    assert(type(gesture.action) == "table", "El gesto debe tener callbacks que sigan al dedo")
    registered[gesture.direction] = gesture.action
  end
end
assert(#gestures == 4 and registered.up and registered.down, "Debe reemplazar tres dedos hacia arriba y hacia abajo")
local swipe_up, swipe_down = registered.up, registered.down

local function last_swipe()
  local direction, phase, progress = (swipe_events[#swipe_events] or ""):match("^omarchy%-spaces%-overview (%a+) (%a+) ([%d%.]+)$")
  assert(phase, "Evento de deslizamiento inesperado: " .. tostring(swipe_events[#swipe_events]))
  return direction, phase, tonumber(progress)
end

-- Hacia arriba delta.y es negativo: el avance crece y se limita a 1.
swipe_up.start({ delta = { x = 0, y = -20 } })
local direction, phase, progress = last_swipe()
assert(direction == "up" and phase == "start" and math.abs(progress - 0.1) < 1e-6, "El inicio debe informar el avance inicial")
swipe_up.update({ delta = { x = 0, y = -80 } })
direction, phase, progress = last_swipe()
assert(phase == "update" and math.abs(progress - 0.5) < 1e-6, "El avance debe acumular el recorrido del dedo")
swipe_up.update({ delta = { x = 0, y = 40 } })
direction, phase, progress = last_swipe()
assert(math.abs(progress - 0.3) < 1e-6, "Volver el dedo atrás debe reducir el avance")
swipe_up.update({ delta = { x = 0, y = -500 } })
direction, phase, progress = last_swipe()
assert(progress == 1, "El avance no debe pasar de 1")
swipe_up.finish({ cancelled = false })
direction, phase, progress = last_swipe()
assert(phase == "finish" and progress == 1, "Al soltar debe informar el avance final")

-- Un deslizamiento nuevo arranca de cero, y uno cancelado se informa como tal.
swipe_up.start({ delta = { x = 0, y = 30 } })
direction, phase, progress = last_swipe()
assert(phase == "start" and progress == 0, "El avance no debe ser negativo ni arrastrar el gesto anterior")
swipe_up.finish({ cancelled = true })
direction, phase = last_swipe()
assert(phase == "cancel", "Un gesto cancelado debe informarse como cancel")

-- Hacia abajo con la grilla abierta la cierra siguiendo al dedo, sin el menú.
overview_layers = { { namespace = "omarchy-spaces-overview", mapped = true } }
swipe_down.start({ delta = { x = 0, y = 50 } })
direction, phase, progress = last_swipe()
assert(direction == "down" and phase == "start" and math.abs(progress - 0.25) < 1e-6, "Hacia abajo debe avanzar con delta.y positivo")
swipe_down.update({ delta = { x = 0, y = 100 } })
swipe_down.finish({ cancelled = false })
direction, phase, progress = last_swipe()
assert(direction == "down" and phase == "finish" and math.abs(progress - 0.75) < 1e-6, "Debe informar el cierre al soltar")
assert(menu_requests == 0, "Con la grilla abierta, hacia abajo no debe abrir el menú de Omarchy")

-- Con la grilla cerrada, hacia abajo sigue abriendo el menú de Omarchy al soltar.
overview_layers = {}
local events_before = #swipe_events
swipe_down.start({ delta = { x = 0, y = 50 } })
swipe_down.update({ delta = { x = 0, y = 100 } })
swipe_down.finish({ cancelled = false })
assert(#swipe_events == events_before, "Con la grilla cerrada, hacia abajo no debe mover el selector")
assert(menu_requests == 1, "Con la grilla cerrada, hacia abajo debe abrir el menú de Omarchy")

print("Gestos de tres dedos hacia arriba y hacia abajo verificados.")
