-- Cambiar de escritorio como en la Mac: el escritorio entero (fondo y ventanas)
-- se desliza y el de al lado entra desde el costado, con una franja oscura
-- entre los dos. Hyprland solo desliza las ventanas, con el fondo quieto, así
-- que el deslizamiento lo dibuja workspace-swipe.qml en una capa propia y el
-- cambio de escritorio real se hace al terminar, debajo de esa capa.
--
-- - Tres dedos a los costados: el escritorio sigue al dedo. Como en la Mac,
--   los dedos a la izquierda traen el escritorio siguiente.
-- - Super + número, Super + Tab, Super + Shift + Tab, Super + Ctrl + Tab y
--   Ctrl + Super + flechas (como en Windows): el mismo deslizamiento hasta el
--   escritorio de destino.
--
-- - libinput confunde algunos swipes de tres dedos con un pellizco (pinch) y
--   esos nunca llegan al gesto horizontal de Hyprland. El servicio
--   workspace-swipe-pinch/ los lee del touchpad y los manda a
--   workspace_swipe_pinch_function, que los desliza igual que un swipe.
--
-- Lua decide a qué escritorio se va (con los escritorios por monitor de
-- Omarchy, 1-10 en cada uno) y cambia de escritorio; el QML solo dibuja.
-- Lua -> QML viaja como evento de Hyprland (custom>>...); QML -> Lua, con
-- Hyprland.dispatch de una función que llama a workspace_swipe_done_function.

-- The slide layer lives in the gmodarelli.spaces shell plugin (Slide.qml),
-- which stays loaded inside omarchy-shell.
local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
-- Optional touchpad helper (extras/touchpad-pinch): libinput reads some
-- three-finger swipes as a pinch, which never reaches Hyprland's horizontal
-- gesture; the helper reads them from the touchpad and forwards them to
-- workspace_swipe_pinch_function. It needs the udev rule installed by
-- extras/touchpad-pinch/install-udev-rule.sh; without it, it exits at once.
-- flock keeps a single helper across hyprland.start and config.reloaded.
local pinch_service = "'" .. (directory .. "/../extras/touchpad-pinch/workspace_swipe_pinch.py"):gsub("'", "'\\''") .. "'"
local start_pinch_service = 'flock -n "${XDG_RUNTIME_DIR:-/tmp}/omarchy-spaces-slide-pinch.lock" python3 -I '
  .. pinch_service

local swipe_event = "omarchy-spaces-slide"
-- Con la vista de escritorios abierta (workspace-overview.qml), el cambio lo
-- dibuja ella sin cerrarse, como Mission Control: se le avisa con este evento
-- (token desde hasta) y ella llama a workspace_swipe_done_function al tenerlo listo.
local overview_switch_event = "omarchy-spaces-overview-switch"
-- Global que workspace-overview.qml pone en true al abrirse y en false al cerrarse.
local overview_visible_global = "omarchy_spaces_overview_visible"
-- Debe coincidir con WlrLayershell.namespace en el QML.
local swipe_layer_namespace = "omarchy-spaces-slide"
-- Función global que llama el QML al terminar de deslizarse.
local workspace_swipe_done_function = "omarchy_spaces_slide_done"
-- Función global que llama el servicio de pinch (workspace_swipe_pinch.py):
-- (fase, dx, dy, time_ms, cancelado), con fase start, update o finish.
local workspace_swipe_pinch_function = "omarchy_spaces_slide_pinch"
-- Si el servicio deja de mandar un pinch a medio camino (se cerró), el gesto se
-- cancela pasado este tiempo, para que la capa no quede tapando la pantalla.
local pinch_idle_timeout_ms = 1000
local slots = (o.workspaces and o.workspaces.slots) or 10
-- Recorrido del dedo, en unidades del gesto, que equivale a un escritorio
-- entero; el de Hyprland (gestures:workspace_swipe_distance) por defecto.
local swipe_distance = 300
-- Al soltar, el cambio se completa si el escritorio pasó la mitad o si el dedo
-- iba rápido (en escritorios por segundo) hacia ese lado.
local commit_ratio = 0.5
local flick_speed = 1.2
local flick_minimum_offset = 0.05
-- Un gesto que dura menos que esto es un golpe de dedo y, si se movió algo,
-- cambia de escritorio. libinput suele entregar un golpe rápido en uno o dos
-- paquetes con el mismo tiempo, y ahí no se puede medir la velocidad.
local flick_max_duration_ms = 150
-- Si el QML no avisa que terminó (no está corriendo o falló), se cambia de
-- escritorio igual pasado este tiempo, para que el atajo nunca se pierda.
local fallback_ms = 1500

local serial = 0
-- Cambio de escritorio esperando que el QML termine de deslizarse.
local pending

local fallback_timer = hl.timer(function()
  if not pending then return end
  local commit = pending.commit
  pending = nil
  commit()
end, { timeout = fallback_ms, type = "oneshot" })
fallback_timer:set_enabled(false)

local function emit(...)
  local fields = { swipe_event }
  for _, value in ipairs({ ... }) do table.insert(fields, tostring(value)) end
  hl.dispatch(hl.dsp.event(table.concat(fields, " ")))
end

local function overview_visible() return _G[overview_visible_global] == true end

local function wait_for_done(token, commit)
  pending = { token = token, commit = commit }
  fallback_timer:set_enabled(true)
end

-- Termina en el acto un cambio que se estaba dibujando, antes de empezar otro.
local function flush_pending()
  if not pending then return end
  fallback_timer:set_enabled(false)
  local commit = pending.commit
  pending = nil
  commit()
end

_G[workspace_swipe_done_function] = function(token)
  if not pending or pending.token ~= tonumber(token) then return end
  fallback_timer:set_enabled(false)
  local commit = pending.commit
  pending = nil
  commit()
end

-- Primer color de un borde de Hyprland (0xAARRGGBB) como color de QML (#AARRGGBB).
local function border_color(option)
  local gradient = hl.get_config(option)
  local color = type(gradient) == "table" and gradient.colors and gradient.colors[1]
  if type(color) == "number" then color = string.format("0x%08X", color) end
  if type(color) ~= "string" then return "#00000000" end
  return (color:gsub("^0[xX]", "#"))
end

-- Lo que el QML necesita para dibujar los bordes de las ventanas.
local function border_fields()
  return border_color("general.col.active_border"), border_color("general.col.inactive_border"),
    tonumber(hl.get_config("general.border_size")) or 0
end

local function regular(workspace) return workspace and workspace.id and workspace.id > 0 end

local function slot_of(id) return (id - 1) % slots + 1 end

-- Escritorio del lugar slot en el monitor activo, como Super + número.
local function slot_workspace(monitor, slot)
  if not monitor or slot < 1 or slot > slots then return nil end
  return o.workspaces.workspace_id(monitor, slot)
end

local function focus_workspace(id)
  return function() hl.dispatch(hl.dsp.focus({ workspace = tostring(id) })) end
end

-- Escritorio desde el que cuentan los atajos relativos (flechas, Tab): el
-- destino del deslizamiento en curso, si lo hay. Hyprland cambia de escritorio
-- recién al terminar, y contar desde el que todavía muestra haría que la
-- segunda tecla rápida apunte al mismo destino que la primera y se pierda.
local function origin_workspace()
  local workspace = hl.get_active_workspace()
  if pending and (pending.keyboard or pending.overview) and pending.target and regular(workspace) then
    return { id = pending.target, monitor = workspace.monitor }
  end
  return workspace
end

--- Atajos de teclado ---------------------------------------------------------

-- Desliza hasta target_id y después corre commit, el cambio de escritorio real.
-- Sin destino conocido, o si es el escritorio actual, cambia en el acto. Si
-- otro atajo todavía se está deslizando, la misma tira sigue de largo hasta el
-- nuevo destino (como en la Mac) en lugar de cortar y empezar de nuevo.
-- Con la vista de escritorios abierta, el cambio lo dibuja ella (sin la capa
-- de deslizamiento a pantalla completa). Cada atajo encadenado termina el
-- anterior y pide el suyo.
local function overview_transition(target_id, commit)
  flush_pending()
  local workspace = hl.get_active_workspace()
  if not regular(workspace) or not target_id or target_id < 1 or target_id == workspace.id then
    commit()
    return
  end
  serial = serial + 1
  wait_for_done(serial, commit)
  pending.overview = true
  pending.target = target_id
  hl.dispatch(hl.dsp.event(overview_switch_event .. " " .. serial .. " " .. workspace.id .. " " .. target_id))
end

local function transition(target_id, commit)
  if overview_visible() then
    overview_transition(target_id, commit)
    return
  end
  if pending and pending.keyboard and target_id and target_id > 0 then
    if target_id ~= pending.target then
      pending.target = target_id
      pending.commit = commit
      fallback_timer:set_enabled(true)
      emit("extend", pending.token, target_id)
    end
    return
  end
  flush_pending()
  local workspace = hl.get_active_workspace()
  if not regular(workspace) or not target_id or target_id < 1 or target_id == workspace.id then
    commit()
    return
  end
  serial = serial + 1
  wait_for_done(serial, commit)
  pending.keyboard = true
  pending.target = target_id
  emit("animate", serial, workspace.id, target_id, border_fields())
end

-- Escritorio abierto vecino en el monitor activo, como m+1 y m-1 de Hyprland,
-- que dan la vuelta al llegar al último.
local function monitor_neighbor(step)
  local monitor = hl.get_active_monitor()
  local current = origin_workspace()
  if not monitor or not regular(current) then return nil end
  local ids = {}
  for _, workspace in ipairs(hl.get_workspaces() or {}) do
    if regular(workspace) and workspace.monitor and workspace.monitor.name == monitor.name then
      table.insert(ids, workspace.id)
    end
  end
  table.sort(ids)
  for index, id in ipairs(ids) do
    if id == current.id then return ids[(index - 1 + step) % #ids + 1] end
  end
  return nil
end

for slot = 1, slots do
  -- Las mismas teclas que Omarchy (por keycode, para cualquier distribución).
  o.rebind("SUPER + code:" .. (slot + 9), "Switch to workspace " .. slot, function()
    transition(slot_workspace(hl.get_active_monitor(), slot), o.workspaces.focus(slot))
  end)
end

-- Con el destino calculado, el cambio va a ese escritorio y no a m+1 o m-1:
-- encadenado, m+1 contaría desde el que Hyprland todavía muestra.
local function monitor_neighbor_transition(step, relative)
  local target = monitor_neighbor(step)
  transition(target, target and focus_workspace(target)
    or function() hl.dispatch(hl.dsp.focus({ workspace = relative })) end)
end

o.rebind("SUPER + TAB", "Next workspace", function() monitor_neighbor_transition(1, "m+1") end)
o.rebind("SUPER + SHIFT + TAB", "Previous workspace", function() monitor_neighbor_transition(-1, "m-1") end)
o.rebind("SUPER + CTRL + TAB", "Former workspace", function()
  local monitor = hl.get_active_monitor()
  local last = hl.get_last_workspace and hl.get_last_workspace()
  local same_monitor = regular(last) and monitor and last.monitor and last.monitor.name == monitor.name
  transition(same_monitor and last.id or nil, function()
    hl.dispatch(hl.dsp.focus({ workspace = "previous_per_monitor" }))
  end)
end)

-- Ctrl + Super + flechas, como en Windows: el escritorio de al lado del mismo
-- monitor, sin dar la vuelta (en el primero o el último no hace nada, igual que
-- el gesto).
local function adjacent_slot_transition(step)
  local monitor = hl.get_active_monitor()
  local workspace = origin_workspace()
  if not regular(workspace) then return end
  local slot = slot_of(workspace.id) + step
  local target = slot_workspace(monitor, slot)
  if target then transition(target, o.workspaces.focus(slot)) end
end

o.rebind("SUPER + CTRL + LEFT", "Previous desktop", function() adjacent_slot_transition(-1) end)
o.rebind("SUPER + CTRL + RIGHT", "Next desktop", function() adjacent_slot_transition(1) end)
-- Omarchy usaba Ctrl + Super + flechas para moverse entre las ventanas de un
-- grupo: pasa a Ctrl + Super + Alt + flechas.
o.bind("SUPER + CTRL + ALT + LEFT", "Move grouped window focus left", hl.dsp.group.prev())
o.bind("SUPER + CTRL + ALT + RIGHT", "Move grouped window focus right", hl.dsp.group.next())

--- Gesto de tres dedos -------------------------------------------------------

-- source: "swipe" (gesto de Hyprland) o "pinch" (servicio de pinch).
local swipe = { active = false }

local function swipe_offset() return swipe.travel / swipe_distance end

-- Los dedos a la izquierda (delta.x negativo) avanzan al escritorio siguiente.
local function add_swipe_delta(event)
  local delta = event and event.delta
  if not (delta and delta.x) then return end
  local before = swipe_offset()
  swipe.travel = swipe.travel - delta.x
  swipe.vertical_travel = swipe.vertical_travel + (delta.y or 0)
  local time = event.time_ms
  if time and swipe.time and time > swipe.time then
    swipe.velocity = (swipe_offset() - before) / ((time - swipe.time) / 1000)
  end
  swipe.time = time or swipe.time
end

-- Hyprland llama a los tres con el evento solo: source queda en "swipe".
local function swipe_start(event, source)
  flush_pending()
  local monitor = hl.get_active_monitor()
  local workspace = hl.get_active_workspace()
  swipe.active = regular(workspace) and monitor ~= nil
  if not swipe.active then return end
  swipe.source = source or "swipe"
  -- Con la vista abierta no se dibuja la capa: al soltar, la vista cambia sola.
  swipe.overview = overview_visible()
  swipe.vertical_travel = 0
  local slot = slot_of(workspace.id)
  serial = serial + 1
  swipe.token = serial
  swipe.travel = 0
  swipe.velocity = 0
  swipe.time = event and event.time_ms
  swipe.start_time = swipe.time
  swipe.previous_slot = slot - 1
  swipe.next_slot = slot + 1
  swipe.previous = slot_workspace(monitor, slot - 1) or 0
  swipe.next = slot_workspace(monitor, slot + 1) or 0
  add_swipe_delta(event)
  if swipe.overview then return end
  emit("start", swipe.token, workspace.id, swipe.previous, swipe.next, border_fields())
  emit("update", swipe.token, string.format("%.4f", swipe_offset()))
end

local function swipe_update(event, source)
  if not swipe.active or swipe.source ~= (source or "swipe") then return end
  add_swipe_delta(event)
  if swipe.overview then return end
  emit("update", swipe.token, string.format("%.4f", swipe_offset()))
end

local function swipe_finish(event, source)
  if not swipe.active or swipe.source ~= (source or "swipe") then return end
  swipe.active = false
  local offset = swipe_offset()
  local direction = offset >= 0 and 1 or -1
  local target = direction > 0 and swipe.next or swipe.previous
  local target_slot = direction > 0 and swipe.next_slot or swipe.previous_slot
  local finish_time = (event and event.time_ms) or swipe.time
  local quick = finish_time and swipe.start_time and finish_time - swipe.start_time <= flick_max_duration_ms
  local flicked = math.abs(offset) >= flick_minimum_offset and (swipe.velocity * direction >= flick_speed or quick)
  -- Un pinch solo cuenta si fue sobre todo horizontal: un pellizco de verdad
  -- no debe cambiar de escritorio.
  local sideways = swipe.source ~= "pinch" or math.abs(swipe.vertical_travel) < math.abs(swipe.travel)
  local commit = target ~= 0 and sideways and not (event and event.cancelled)
    and (math.abs(offset) >= commit_ratio or flicked)
  if swipe.overview then
    if commit then overview_transition(target, o.workspaces.focus(target_slot)) end
    return
  end
  if commit then wait_for_done(swipe.token, o.workspaces.focus(target_slot)) end
  emit("finish", swipe.token, commit and target or 0)
end

-- Reemplaza los gestos de Omarchy, que cambiaban de golpe al soltar.
for _, direction in ipairs({ "left", "right" }) do
  hl.gesture({ fingers = 3, direction = direction, action = "unset" })
end
hl.gesture({
  fingers = 3,
  direction = "horizontal",
  action = { start = swipe_start, update = swipe_update, finish = swipe_finish },
})

--- Swipes que libinput tomó como pinch ------------------------------------

local pinch_watchdog = hl.timer(function()
  swipe_finish({ cancelled = true }, "pinch")
end, { timeout = pinch_idle_timeout_ms, type = "oneshot" })
pinch_watchdog:set_enabled(false)

_G[workspace_swipe_pinch_function] = function(phase, dx, dy, time_ms, cancelled)
  local event = {
    type = "pinch",
    delta = { x = tonumber(dx) or 0, y = tonumber(dy) or 0 },
    time_ms = tonumber(time_ms),
    cancelled = cancelled == true,
  }
  if phase == "start" then
    -- El libinput del servicio y el de Hyprland lo clasificaron distinto: si
    -- Hyprland ya lo sigue como swipe, ese gana y el pinch se descarta.
    if swipe.active and swipe.source == "swipe" then return end
    swipe_start(event, "pinch")
  elseif phase == "update" then
    swipe_update(event, "pinch")
  elseif phase == "finish" then
    pinch_watchdog:set_enabled(false)
    swipe_finish(event, "pinch")
    return
  else
    return
  end
  -- set_enabled(true) vuelve a contar desde cero.
  if swipe.active and swipe.source == "pinch" then pinch_watchdog:set_enabled(true) end
end

-- Sin animación de capa: tiene que aparecer y desaparecer en el mismo cuadro
-- que el escritorio real, al que tapa exacto.
hl.layer_rule({ match = { namespace = "^" .. swipe_layer_namespace .. "$" }, no_anim = true, animation = "none" })

local function start_pinch_helper() hl.exec_cmd(start_pinch_service) end
hl.on("hyprland.start", start_pinch_helper)
hl.on("config.reloaded", start_pinch_helper)
