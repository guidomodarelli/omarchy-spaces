local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
-- The overview lives in the gmodarelli.spaces shell plugin (Overview.qml), which
-- stays loaded inside omarchy-shell: every request travels as a Hyprland event
-- (custom>>...), which the shell already listens to, without starting a process.
local switcher_event = "omarchy-spaces-switcher"
-- Adding, removing, reordering and renaming desktops from the overview's bar.
dofile(directory .. "/desktops.lua")
-- Mientras el selector está abierto, Hyprland usa este submap, para que ningún
-- atajo con el modificador apretado (como Super + clic, que mueve ventanas en
-- Omarchy) se quede con el clic antes de que llegue a las tarjetas. Dentro
-- solo existen los atajos que recorren las ventanas.
local overview_submap = "omarchy-spaces-overview"
-- Mantener Tab apretado recorre las ventanas: espera hold_delay_ms y después
-- avanza una cada hold_interval_ms. La repetición del teclado (40 por segundo)
-- sería demasiado rápida para ver cada ventana.
local hold_delay_ms = 400
local hold_interval_ms = 300
-- Los dos modos del selector y sus atajos, con Alt como en Windows (Super + Tab
-- y Super + ` quedan para Omarchy: siguiente escritorio y consola Quake).
-- grid: una tarjeta por ventana, cada una con el escritorio en miniatura.
-- single: una ventana a la vez, en su lugar. Los dos se confirman al soltar Alt.
-- direction: 1 avanza a la ventana siguiente y -1 vuelve a la anterior; Alt +
-- Shift + Tab recorre la grilla al revés y sigue el mismo gesto que Alt + Tab.
local modes = {
  { name = "grid", keys = "ALT + TAB", direction = 1, description = "Show the windows on this desktop" },
  { name = "grid", keys = "ALT + SHIFT + TAB", direction = -1, description = "Show the windows on this desktop, backwards" },
  { name = "single", keys = "ALT + grave", direction = 1, description = "Cycle through the windows on this desktop one at a time" },
}
-- El Alt + Tab de Omarchy (pasar a la siguiente ventana y traerla al frente)
-- pasa a Alt + Escape, como en Windows, y Alt + Shift + Tab a Alt + Shift +
-- Escape. Se registran antes que los modos porque o.rebind de Alt + Tab y de
-- Alt + Shift + Tab borra los dos atajos de Omarchy en cada tecla.
local window_cycle_bindings = {
  { keys = "ALT + ESCAPE", description = "Focus on next window", dispatcher = hl.dsp.window.cycle_next() },
  { keys = "ALT + ESCAPE", description = "Reveal active window on top", dispatcher = hl.dsp.window.bring_to_top() },
  { keys = "ALT + SHIFT + ESCAPE", description = "Reveal active window on top", dispatcher = hl.dsp.window.alter_zorder({ mode = "bottom" }) },
  { keys = "ALT + SHIFT + ESCAPE", description = "Focus on previous window", dispatcher = hl.dsp.window.cycle_next({ next = false }) },
}
local serial = 0
local steps = 0
local gesture_id
local gesture_mode
local gesture_direction = 1
local function send(finish)
  serial = math.max(serial + 1, os.time() * 1000000 + math.floor(os.clock() * 1000) % 1000000)
  gesture_id = gesture_id or serial
  hl.dispatch(hl.dsp.event(string.format("%s gesture %.0f %.0f %d %s %s", switcher_event, serial, gesture_id, steps,
    tostring(finish), gesture_mode)))
end

-- Un Tab fuera del submap, o de otro modo, empieza un gesto nuevo. Hyprland no
-- dispara el atajo de soltar Alt si en el medio se soltó un botón del mouse,
-- así que después de elegir con un clic confirm() no corre: el selector sale
-- solo del submap y acá se descarta el gesto que quedó a medias.
local function step(mode, direction)
  if hl.get_current_submap() ~= overview_submap or mode ~= gesture_mode then
    steps = 0
    gesture_id = nil
    gesture_mode = mode
    hl.dispatch(hl.dsp.submap(overview_submap))
  end
  gesture_direction = direction
  steps = steps + direction
  send(false)
end

local hold_timer
hold_timer = hl.timer(function()
  -- set_timeout fija solo el próximo disparo; activar el timer vuelve a
  -- esperar hold_delay_ms, el valor con el que se creó.
  hold_timer:set_timeout(hold_interval_ms)
  step(gesture_mode, gesture_direction)
end, { timeout = hold_delay_ms, type = "repeat" })
hold_timer:set_enabled(false)

local function release_tab() hold_timer:set_enabled(false) end

local function confirm()
  hold_timer:set_enabled(false)
  if hl.get_current_submap() == overview_submap then hl.dispatch(hl.dsp.submap("reset")) end
  -- Sin gesto (Alt solo, sin Tab) no hay nada que confirmar. Con gesto, steps
  -- puede volver a 0 (Tab y después Shift + Tab): es la ventana del principio.
  if not gesture_id then return end
  send(true)
  steps = 0
  gesture_id = nil
end


-- Ctrl + Super + flecha arriba, como Ctrl + flecha arriba en la Mac: abre la
-- grilla con la barra de escritorios agrandada (o la cierra). Junto a Ctrl +
-- Super + flechas a los costados, que cambian de escritorio.
o.bind("SUPER + CTRL + UP", "Show desktops and windows (Mission Control)", function()
  hl.dispatch(hl.dsp.event(switcher_event .. " mission-control"))
end)

-- Hyprland busca el atajo de una tecla soltada en el submap que estaba activo
-- cuando se apretó: por eso soltar Tab es un atajo universal y no uno del
-- submap. Soltar Tab, aunque Alt ya no esté apretado, deja de recorrer.
local release_options = { release = true, ignore_mods = true, non_consuming = true, transparent = true, submap_universal = true }

for _, binding in ipairs(window_cycle_bindings) do
  o.bind(binding.keys, binding.description, binding.dispatcher)
end

for _, mode in ipairs(modes) do
  local function press_tab()
    step(mode.name, mode.direction)
    hold_timer:set_enabled(true)
  end

  o.rebind(mode.keys, mode.description, press_tab)
  hl.define_submap(overview_submap, function()
    hl.bind(mode.keys, press_tab, { description = mode.description })
  end)
  o.bind(mode.keys, "Stop cycling through windows", release_tab, release_options)
end

-- Soltar Alt no puede ser un atajo de soltar común: si Alt se suelta mientras
-- Tab sigue apretado (las dos teclas a la vez), Hyprland ve una tecla de más y
-- el atajo solo coincide a medias, así que nunca se dispara. En cambio, apretar
-- Alt pide a Hyprland que vuelva a llamar a este mismo atajo cuando se suelte
-- esa tecla, sin importar qué otras sigan apretadas: lo hace el dispatcher
-- global, que acá no avisa a ninguna app porque ninguna registró
-- alt_release_shortcut. La segunda llamada de cada tecla es su suelta. Se usa
-- o.bind y no o.rebind: Alt izquierdo mantenido ya tiene el dictado.
local alt_release_shortcut = "omarchy-spaces:alt-release"
local alt_options = { non_consuming = true, transparent = true, ignore_mods = true, submap_universal = true }

for _, key in ipairs({ "Alt_L", "Alt_R" }) do
  local held = false
  o.bind("ALT + " .. key, "Focus the selected window when Alt is released", function()
    if held then
      held = false
      confirm()
      return
    end
    held = true
    hl.dispatch(hl.dsp.global(alt_release_shortcut))
  end, alt_options)
end

-- Tres dedos hacia arriba en el touchpad abre la grilla como Mission Control:
-- las ventanas salen de su lugar en pantalla y siguen al dedo hasta su tarjeta.
-- Tres dedos hacia abajo la cierra siguiendo al dedo, como en la Mac.
-- Reemplaza el gesto de Omarchy que abría la consola Quake (sigue en Super + `);
-- tres dedos hacia abajo sigue abriendo el menú de Omarchy cuando la grilla no
-- está abierta. Cada movimiento viaja como evento de Hyprland (custom>>...), que
-- Quickshell ya escucha por su socket: lanzar un `quickshell ipc` por
-- movimiento no llegaría a seguir el dedo.
local swipe_event = "omarchy-spaces-overview"
-- Namespace de la capa del selector (WlrLayershell.namespace en el QML).
local overview_layer_namespace = "omarchy-spaces-overview"
local omarchy_menu_shortcut = "omarchy:menu.root"
-- Recorrido, en las unidades del gesto, que lleva la grilla de cerrada a abierta;
-- del orden de los gestos de Hyprland (la consola Quake usa 150, cerrar 200).
local swipe_distance = 200

local function overview_open()
  for _, layer in ipairs(hl.get_layers({ namespace = overview_layer_namespace }) or {}) do
    if layer.mapped ~= false then return true end
  end
  return false
end

-- Crea las callbacks de un deslizamiento. direction es "up" o "down"; el
-- avance es lo recorrido en esa dirección, de 0 a 1. Hacia arriba la
-- coordenada y del touchpad baja. on_idle_finish corre al soltar cuando el
-- gesto no correspondía al selector (abajo con la grilla cerrada).
local function swipe_action(direction, applies, on_idle_finish)
  local sign = direction == "up" and -1 or 1
  local travel = 0
  local active = false

  local function emit(phase)
    local progress = math.max(0, math.min(1, travel / swipe_distance))
    hl.dispatch(hl.dsp.event(string.format("%s %s %s %.3f", swipe_event, direction, phase, progress)))
  end

  local function add_delta(event)
    local delta = event and event.delta
    if delta and delta.y then travel = travel + sign * delta.y end
  end

  return {
    start = function(event)
      travel = 0
      active = applies()
      if not active then return end
      add_delta(event)
      emit("start")
    end,
    update = function(event)
      if not active then return end
      add_delta(event)
      emit("update")
    end,
    finish = function(event)
      if not active then
        -- Como el gesto original de Omarchy, que corría al soltar aunque se cancelara.
        if on_idle_finish then on_idle_finish() end
        return
      end
      active = false
      emit(event and event.cancelled and "cancel" or "finish")
    end,
  }
end

hl.gesture({ fingers = 3, direction = "up", action = "unset" })
hl.gesture({ fingers = 3, direction = "up", action = swipe_action("up", function() return true end) })
hl.gesture({ fingers = 3, direction = "down", action = "unset" })
hl.gesture({
  fingers = 3,
  direction = "down",
  action = swipe_action("down", overview_open, function()
    hl.dispatch(hl.dsp.global(omarchy_menu_shortcut))
  end),
})
