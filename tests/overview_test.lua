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
-- Switcher layers returned by hl.get_layers: empty means the grid is closed.
local overview_layers = {}
local still_layers = {}
local active_workspace = { id = 2 }
local candidate = { address = "0xabc", mapped = true, workspace = active_workspace }
local selections = {}
local frame_options = {
  ["general.col.active_border"] = { colors = { "0xFF81A1C1" } },
  ["general.col.inactive_border"] = { colors = { "0xFF555555" } },
  ["general.border_size"] = 2,
  ["decoration.rounding"] = 12,
  ["plugin.hyprbars.bar_height"] = 30,
  ["plugin.hyprbars.bar_color"] = 0xFF3B4252,
  ["plugin.hyprbars.col.text"] = "0xFFD8DEE9",
  ["plugin.hyprbars.workspace_tag"] = "omarchy-titlebar",
}

-- Stand-in for hl.timer: stores the state and the callback to fire it by hand.
local function new_timer(callback, options)
  hold_timer = { callback = callback, timeout = options.timeout, type = options.type, enabled = true, next_timeout = options.timeout }
  function hold_timer:set_enabled(enabled)
    self.enabled = enabled
    if enabled then self.next_timeout = self.timeout end
  end
  function hold_timer:set_timeout(timeout) self.next_timeout = timeout end
  function hold_timer:fire()
    assert(self.enabled, "The hold-Tab timer must not fire while disabled")
    self.callback()
  end
  return hold_timer
end

-- Release shortcuts are stored separately: Super + Tab has one for pressing
-- and another for releasing.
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
  layer_rule = function(rule) still_layers[rule.match.namespace] = rule.no_anim end,
  plugin = { hyprbars = {} },
  get_config = function(option) return frame_options[option] end,
  get_active_workspace = function() return active_workspace end,
  get_window = function(selector)
    if selector == "address:" .. candidate.address then return candidate end
  end,
  gesture = function(gesture) table.insert(gestures, gesture) end,
  get_layers = function(filter)
    assert(filter and filter.namespace == "omarchy-spaces-overview", "It must look up only the switcher layer")
    return overview_layers
  end,
  dispatch = function(dispatcher)
    if dispatcher.focus or dispatcher.alter_zorder then
      table.insert(selections, dispatcher)
      return
    end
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
    focus = function(options) return { focus = options.window } end,
    submap = function(name) return { submap = name } end,
    global = function(name) return { global = name } end,
    event = function(data) return { event = data } end,
    window = {
      cycle_next = function(options) return { cycle_next = not options or options.next ~= false } end,
      bring_to_top = function() return { bring_to_top = true } end,
      alter_zorder = function(options) return { alter_zorder = options.mode, window = options.window } end,
    },
  },
  define_submap = function(name, define)
    defining_submap = name
    define()
    defining_submap = nil
  end,
  bind = function(key, callback, options)
    assert(defining_submap, "hl.bind must only be used inside the switcher submap")
    submap_bindings[key] = { submap = defining_submap, callback = callback, options = options }
  end,
}

-- The switcher loads workspace-desktops.lua, which reads its state file: with
-- a temporary XDG_STATE_HOME the test neither reads nor writes the session's.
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

-- Ctrl + Super + up arrow opens the grid with the desktops bar
-- (the QML's missionControl), starting the switcher if it was not running.
assert(bindings["SUPER + CTRL + UP"], "Ctrl + Super + up arrow must open the desktops view")
bindings["SUPER + CTRL + UP"].callback()
assert(commands[#commands] == "omarchy-spaces-switcher mission-control",
  "Ctrl + Super + up arrow must request mission-control from the plugin: " .. tostring(commands[#commands]))
assert(type(_G.omarchy_spaces_desktop_add) == "function" and type(_G.omarchy_spaces_desktop_remove) == "function",
  "The switcher must load the functions to add and remove desktops")
for index = #commands, 1, -1 do commands[index] = nil end

local function gesture(index)
  local serial, id, steps, finish = commands[index]:match("gesture (%d+) (%d+) (%-?%d+) (%a+)")
  assert(serial and id and steps and finish)
  return tonumber(serial), id, tonumber(steps), finish
end

local function cycle_bindings_of(key)
  local found = {}
  for _, binding in ipairs(cycle_bindings) do
    if binding.key == key then table.insert(found, binding) end
  end
  return found
end

assert(hold_timer and hold_timer.type == "repeat" and not hold_timer.enabled, "The hold-Tab timer must start disabled")

-- Alt + Tab and Alt + Shift + Tab belong to window-cycle.lua (no effect),
-- Alt + Escape stays free and Super + ` stays with the Quake console.
for _, key in ipairs({ "ALT + TAB", "ALT + SHIFT + TAB", "ALT + ESCAPE", "ALT + SHIFT + ESCAPE", "SUPER + grave" }) do
  assert(not bindings[key] and #cycle_bindings_of(key) == 0, key .. " must not belong to the switcher")
end

-- The modifier does not use a release shortcut: Hyprland does not fire it if
-- Tab is still held when it is released. Pressing it asks Hyprland to call the
-- same shortcut again on release (hl.dsp.global), and that second call confirms.
local modifier_of = { Alt_L = "ALT", Alt_R = "ALT", Super_L = "SUPER", Super_R = "SUPER" }
local function modifier_binding(key)
  local binding = bindings[modifier_of[key] .. " + " .. key]
  assert(binding and not binding.options.release, key .. " must be a press shortcut, not a release one")
  assert(binding.options.submap_universal and binding.options.non_consuming, key .. " must not take the key away from other shortcuts")
  return binding
end
local function press_modifier(key)
  local requests = #release_requests
  modifier_binding(key).callback()
  assert(#release_requests == requests + 1, "Pressing " .. key .. " must request the notice of its release")
end
local function release_modifier(key)
  local requests = #release_requests
  modifier_binding(key).callback()
  assert(#release_requests == requests, "Releasing " .. key .. " must not request another notice")
end
local function press_super(key) press_modifier(key or "Super_L") end
local function release_super(key) release_modifier(key or "Super_L") end
local function press_alt(key) press_modifier(key or "Alt_L") end
local function release_alt(key) release_modifier(key or "Alt_L") end

assert(bindings["SUPER + TAB (release)"].options.submap_universal, "Releasing Tab must stop the repetition in any submap")
press_super()
release_super()
assert(#commands == 0, "Pressing and releasing Super without Tab must not open the switcher")

-- The switcher's submap has no mouse shortcuts.
local overview_submap = submap_bindings["SUPER + TAB"].submap
for key in pairs(submap_bindings) do assert(not key:find("mouse"), key) end

press_super()
press_super("Super_R")
bindings["SUPER + TAB"].callback()
assert(current_submap == overview_submap, "The first Super + Tab must enter the switcher submap")
submap_bindings["SUPER + TAB"].callback()
-- Super is released before Tab, as when releasing both at once: it still confirms.
release_super()
assert(current_submap == "default", "Releasing Super must return to the normal submap")
bindings["SUPER + TAB (release)"].callback()
release_super("Super_R")
assert(#commands == 3)

local first_serial, first_id, first_steps, first_finish = gesture(1)
local second_serial, second_id, second_steps, second_finish = gesture(2)
local last_serial, last_id, last_steps, last_finish = gesture(3)
assert(first_serial < second_serial and second_serial < last_serial)
assert(first_id == second_id and second_id == last_id)
assert(first_steps == 1 and second_steps == 2 and last_steps == 2)
assert(first_finish == "false" and second_finish == "false" and last_finish == "true")

-- After picking with a click, Hyprland may not fire the Super-release shortcut:
-- the switcher leaves the submap on its own and the next Super + Tab starts a
-- new gesture, instead of continuing the one the click cancelled.
press_super()
bindings["SUPER + TAB"].callback()
local _, clicked_id = gesture(4)
current_submap = "default"
bindings["SUPER + TAB"].callback()
local _, next_id, next_steps, next_finish = gesture(5)
assert(next_id ~= clicked_id, "An Super + Tab after the click must start a new gesture")
assert(next_steps == 1 and next_finish == "false")
assert(current_submap == overview_submap)

release_super()

-- Holding Tab: waits hold_delay_ms, advances one window per tick and stops
-- when Tab or Super is released.
local before_hold = #commands
press_super()
bindings["SUPER + TAB"].callback()
assert(hold_timer.enabled and hold_timer.next_timeout == 400, "Holding Tab must wait 400 ms before repeating")
local _, hold_id = gesture(before_hold + 1)
hold_timer:fire()
assert(hold_timer.next_timeout == 300, "After the wait it must advance every 300 ms")
hold_timer:fire()
local _, held_id, held_steps = gesture(before_hold + 3)
assert(held_id == hold_id and held_steps == 3, "Each tick must advance one window of the same gesture")
bindings["SUPER + TAB (release)"].callback()
assert(not hold_timer.enabled, "Releasing Tab must stop the repetition")
bindings["SUPER + TAB"].callback()
assert(hold_timer.enabled and hold_timer.next_timeout == 400, "Pressing Tab again must wait again before repeating")
release_super()
assert(not hold_timer.enabled, "Releasing Super must stop the repetition")
local _, _, final_steps, final_finish = gesture(#commands)
assert(final_steps == 4 and final_finish == "true", "Releasing Super must confirm the window the repetition reached")

-- Only the gesture's modifier confirms: releasing Alt (for example after
-- holding it for dictation) during Super + Tab leaves the grid open, and
-- releasing Super confirms.
press_super()
bindings["SUPER + TAB"].callback()
local before_alt = #commands
press_alt()
release_alt()
assert(#commands == before_alt and current_submap == overview_submap, "Releasing Alt must not confirm a Super + Tab gesture")
bindings["SUPER + TAB (release)"].callback()
release_super()
local _, _, _, super_finish = gesture(#commands)
assert(super_finish == "true" and current_submap == "default", "Releasing Super must confirm the Super + Tab gesture")

-- Both modes travel to the switcher: Super + Tab opens the grid and Alt + `
-- shows one window at a time. Changing mode starts a new gesture.
local function mode_of(index) return commands[index]:match("gesture %d+ %d+ %-?%d+ %a+ (%a+)") end
assert(mode_of(1) == "grid", "Super + Tab must open the grid")
assert(submap_bindings["ALT + grave"], "Alt + ` must keep cycling inside the submap")
assert(bindings["ALT + grave (release)"].options.submap_universal, "Releasing ` must stop the repetition in any submap")
press_alt()
bindings["SUPER + TAB"].callback()
local _, grid_id = gesture(#commands)
bindings["ALT + grave"].callback()
local _, single_id, single_steps = gesture(#commands)
assert(still_layers["^omarchy-spaces-preview$"] and still_layers["^omarchy-spaces-overview$"],
  "Las capas de Alt + grave y de la vista de tareas no deben sumar el fundido de Hyprland")
assert(commands[#commands]:match("single #FF81A1C1 #FF555555 2 #FF3B4252 30 12 #FFD8DEE9 omarchy%-titlebar$"),
  "La vista previa debe recibir las medidas y los colores reales de Hyprbars")
assert(mode_of(#commands) == "single", "Alt + ` must show one window at a time")
assert(single_id ~= grid_id and single_steps == 1, "Changing mode must start a new gesture")
submap_bindings["ALT + grave"].callback()
local _, same_id, same_steps = gesture(#commands)
assert(same_id == single_id and same_steps == 2, "Alt + ` inside the submap must continue the same gesture")
bindings["ALT + grave (release)"].callback()
release_alt()
local _, _, _, single_finish = gesture(#commands)
assert(single_finish == "true" and mode_of(#commands) == "single", "Releasing Alt must confirm in single mode")

-- La vista previa solo elige una vez y retira su capa después de elevar
-- la ventana. El clic y la liberación de Alt pueden llegar juntos.
assert(#selections == 0, "Recorrer ventanas no debe mover el foco ni el orden")
local pick = omarchy_spaces_finish_preview
pick(tonumber(single_id), candidate.address, active_workspace.id)
assert(#selections == 2 and selections[1].focus == candidate and selections[2].window == candidate
  and selections[2].alter_zorder == "top", "Solo la ventana confirmada debe recibir foco y quedar arriba")
assert(commands[#commands] == "omarchy-spaces-switcher picked " .. single_id)
pick(tonumber(single_id), candidate.address, active_workspace.id)
assert(#selections == 2, "Una confirmación repetida no puede volver a enfocar")

local function start_preview()
  press_alt()
  bindings["ALT + grave"].callback()
  local _, identifier = gesture(#commands)
  return tonumber(identifier)
end

local cancelled_id = start_preview()
hold_timer:fire()
local escape = submap_bindings.Escape
assert(escape.options.ignore_mods and not bindings.Escape, "Escape debe funcionar con Alt solo dentro del selector")
escape.callback()
local cancelled_count = #commands
assert(commands[cancelled_count] == "omarchy-spaces-switcher cancel " .. cancelled_id)
assert(current_submap == "default" and not hold_timer.enabled, "Escape debe detener la repetición y liberar el teclado")
release_alt()
assert(#commands == cancelled_count, "Soltar Alt después de Escape no debe confirmar")

local next_preview = start_preview()
pick(cancelled_id, candidate.address, active_workspace.id)
assert(current_submap == overview_submap and #selections == 2, "Una respuesta tardía no debe cerrar la selección nueva")
pick(next_preview)
assert(current_submap == "default" and not hold_timer.enabled, "Un clic afuera cancela también la repetición")
release_alt()
assert(#selections == 2)

-- Shift invierte el recorrido sin iniciar otro gesto ni volver a abrir la capa.
local previous = "ALT + SHIFT + grave"
assert(bindings[previous] and submap_bindings[previous], "El recorrido inverso debe funcionar al abrir y dentro del selector")
press_alt()
bindings[previous].callback()
local _, reverse_id, reverse_steps = gesture(#commands)
assert(reverse_steps == -1 and mode_of(#commands) == "single", "El primer toque debe retroceder una ventana")
assert(commands[#commands]:match("single %S+ %S+ 2 %S+ 30 12 "), "Al abrir hacia atrás también se envía la decoración")
hold_timer:fire()
local _, repeated_id, repeated_steps = gesture(#commands)
assert(repeated_id == reverse_id and repeated_steps == -2, "Mantener el atajo debe repetir hacia atrás")
bindings[previous .. " (release)"].callback()
assert(not hold_timer.enabled, "Soltar el acento grave debe parar la repetición inversa")
submap_bindings["ALT + grave"].callback()
submap_bindings["ALT + grave"].callback()
submap_bindings[previous].callback()
release_alt()
local _, mixed_preview, mixed_steps, mixed_finish = gesture(#commands)
assert(mixed_preview == reverse_id and mixed_steps == -1 and mixed_finish == "true",
  "Cambiar de dirección debe conservar la selección hasta soltar Alt")
pick(tonumber(reverse_id))
assert(#selections == 2 and current_submap == "default")

-- La ventana puede desaparecer, ocultarse o cambiar de escritorio mientras
-- Quickshell envía la selección. Nunca elevar la que haya quedado activa.
local function confirm_missing(address, workspace_id)
  local identifier = start_preview()
  release_alt()
  pick(identifier, address, workspace_id)
  assert(#selections == 2, "El objetivo inválido debe conservar las demás ventanas")
  assert(commands[#commands] == "omarchy-spaces-switcher picked " .. identifier, "La vista previa debe retirarse")
end
confirm_missing("0xdef", active_workspace.id)
confirm_missing(candidate.address, active_workspace.id + 1)
candidate.hidden = true
confirm_missing(candidate.address, active_workspace.id)
candidate.hidden = false
candidate.mapped = false
confirm_missing(candidate.address, active_workspace.id)
candidate.mapped = true
candidate.workspace = { id = 3 }
confirm_missing(candidate.address, active_workspace.id)
candidate.workspace = active_workspace

hl.plugin = nil
local no_bar = start_preview()
assert(commands[#commands]:match("single %S+ %S+ 2 %S+ 0 12 "), "Sin Hyprbars la captura queda sin barra")
pick(no_bar, candidate.address, active_workspace.id)
local clicked_count = #commands
release_alt()
assert(#commands == clicked_count and #selections == 4, "Al elegir con el mouse, soltar Alt no debe elegir otra vez")

-- Super + Shift + Tab walks the grid backwards: the first press already goes to
-- the previous window, continues the same gesture as Super + Tab and holding it
-- repeats backwards.
assert(submap_bindings["SUPER + SHIFT + TAB"], "Super + Shift + Tab must keep cycling inside the submap")
press_super()
bindings["SUPER + SHIFT + TAB"].callback()
local _, back_id, back_steps = gesture(#commands)
assert(back_steps == -1 and mode_of(#commands) == "grid", "Super + Shift + Tab must open the grid on the previous window")
hold_timer:fire()
local _, held_back_id, held_back_steps = gesture(#commands)
assert(held_back_id == back_id and held_back_steps == -2, "Holding Super + Shift + Tab must keep going backwards")
bindings["SUPER + TAB (release)"].callback()
submap_bindings["SUPER + TAB"].callback()
submap_bindings["SUPER + TAB"].callback()
local _, mixed_id, mixed_steps = gesture(#commands)
assert(mixed_id == back_id and mixed_steps == 0, "Tab and Shift + Tab must move the same gesture")
release_super()
local _, _, home_steps, home_finish = gesture(#commands)
assert(home_steps == 0 and home_finish == "true", "Returning to the starting window must also be confirmed on Super release")

-- Mientras Super sigue pulsado, Escape llega al submapa de Hyprland.
-- Cancelar tiene que cortar tanto la repetición como la confirmación.
press_super()
bindings["SUPER + TAB"].callback()
hold_timer:fire()
local _, cancelled_grid = gesture(#commands)
escape.callback()
local cancelled_grid_count = #commands
assert(commands[cancelled_grid_count] == "omarchy-spaces-switcher cancel " .. cancelled_grid,
  "Escape debe cancelar la grilla aun con Super pulsado")
assert(current_submap == "default" and not hold_timer.enabled, "Escape debe liberar la grilla y detener Tab")
release_super()
assert(#commands == cancelled_grid_count, "Soltar Super después de cancelar no debe elegir una ventana")

-- El cierre de la primera grilla puede llegar desde Quickshell después de
-- iniciar otro gesto. El segundo tiene que conservar el submapa y el timer.
press_super()
bindings["SUPER + TAB"].callback()
local _, next_grid = gesture(#commands)
omarchy_spaces_finish_grid(tonumber(cancelled_grid))
assert(current_submap == overview_submap and hold_timer.enabled, "El cierre anterior interrumpió el nuevo Super + Tab")
hold_timer:fire()
local _, repeated_grid, grid_steps = gesture(#commands)
assert(repeated_grid == next_grid and grid_steps == 2, "La repetición debe continuar el mismo gesto")
omarchy_spaces_finish_grid(tonumber(next_grid))
assert(current_submap == "default" and not hold_timer.enabled, "Un clic en la grilla actual debe liberar el teclado")
local clicked_grid_count = #commands
release_super()
assert(#commands == clicked_grid_count, "Soltar Super después de un clic no debe confirmar dos veces")

print("Grid and single modes, switcher submap, repetition while holding Tab and confirmation on Super or Alt release (also before Tab) verified, also backwards with Super + Shift + Tab.")

-- Three fingers: Omarchy's up (Quake console) and down (menu) gestures are
-- removed and the switcher's are registered.
local registered = {}
for index, gesture in ipairs(gestures) do
  assert(gesture.fingers == 3, "The switcher gestures are three-finger")
  if gesture.action == "unset" then
    assert(not registered[gesture.direction], "Omarchy's gesture must be removed before registering the new one")
  else
    assert(type(gesture.action) == "table", "The gesture must have callbacks that follow the finger")
    registered[gesture.direction] = gesture.action
  end
end
assert(#gestures == 4 and registered.up and registered.down, "It must replace three fingers up and down")
local swipe_up, swipe_down = registered.up, registered.down

local function last_swipe()
  local direction, phase, progress = (swipe_events[#swipe_events] or ""):match("^omarchy%-spaces%-overview (%a+) (%a+) ([%d%.]+)$")
  assert(phase, "Unexpected swipe event: " .. tostring(swipe_events[#swipe_events]))
  return direction, phase, tonumber(progress)
end

-- Going up, delta.y is negative: progress grows and is capped at 1.
swipe_up.start({ delta = { x = 0, y = -20 } })
local direction, phase, progress = last_swipe()
assert(direction == "up" and phase == "start" and math.abs(progress - 0.1) < 1e-6, "The start must report the initial progress")
swipe_up.update({ delta = { x = 0, y = -80 } })
direction, phase, progress = last_swipe()
assert(phase == "update" and math.abs(progress - 0.5) < 1e-6, "Progress must accumulate the finger travel")
swipe_up.update({ delta = { x = 0, y = 40 } })
direction, phase, progress = last_swipe()
assert(math.abs(progress - 0.3) < 1e-6, "Moving the finger back must reduce progress")
swipe_up.update({ delta = { x = 0, y = -500 } })
direction, phase, progress = last_swipe()
assert(progress == 1, "Progress must not exceed 1")
swipe_up.finish({ cancelled = false })
direction, phase, progress = last_swipe()
assert(phase == "finish" and progress == 1, "On release it must report the final progress")

-- A new swipe starts from zero, and a cancelled one is reported as such.
swipe_up.start({ delta = { x = 0, y = 30 } })
direction, phase, progress = last_swipe()
assert(phase == "start" and progress == 0, "Progress must not be negative nor carry over the previous gesture")
swipe_up.finish({ cancelled = true })
direction, phase = last_swipe()
assert(phase == "cancel", "A cancelled gesture must be reported as cancel")

-- Down with the grid open closes it following the finger, without the menu.
overview_layers = { { namespace = "omarchy-spaces-overview", mapped = true } }
swipe_down.start({ delta = { x = 0, y = 50 } })
direction, phase, progress = last_swipe()
assert(direction == "down" and phase == "start" and math.abs(progress - 0.25) < 1e-6, "Down must advance with positive delta.y")
swipe_down.update({ delta = { x = 0, y = 100 } })
swipe_down.finish({ cancelled = false })
direction, phase, progress = last_swipe()
assert(direction == "down" and phase == "finish" and math.abs(progress - 0.75) < 1e-6, "It must report the close on release")
assert(menu_requests == 0, "With the grid open, down must not open Omarchy's menu")

-- With the grid closed, down still opens Omarchy's menu on release.
overview_layers = {}
local events_before = #swipe_events
swipe_down.start({ delta = { x = 0, y = 50 } })
swipe_down.update({ delta = { x = 0, y = 100 } })
swipe_down.finish({ cancelled = false })
assert(#swipe_events == events_before, "With the grid closed, down must not move the switcher")
assert(menu_requests == 1, "With the grid closed, down must open Omarchy's menu")

print("Three-finger up and down gestures verified.")
