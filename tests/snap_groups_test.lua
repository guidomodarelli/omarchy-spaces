-- El vigilante de grupos con un compositor mínimo: sin consultas IPC y con
-- el temporizador avanzado a mano, cuadro por cuadro.
local workspace = { id = 1 }
local monitor = { x = 0, y = 0, width = 1600, height = 900, scale = 1, reserved = {} }
local function client(address, x, width)
  return { address = address, stable_id = address .. "1", at = { x = x, y = 0 }, size = { x = width, y = 900 },
    fullscreen = 0, floating = true, mapped = true, hidden = false, pinned = false,
    workspace = workspace, monitor = monitor }
end
local windows = { ["0xa"] = client("0xa", 0, 800), ["0xb"] = client("0xb", 800, 800) }
local focused = windows["0xa"]
local events, sent, timers = {}, {}, {}
local config = {
  ["general.gaps_out"] = { top = 0, right = 0, bottom = 0, left = 0 },
  ["general.gaps_in"] = { top = 0, right = 0, bottom = 0, left = 0 },
  ["general.border_size"] = 0,
}

o = { has_tag = function() return false end, rebind = function() end }
local function noop() return function() end end
hl = {
  get_active_window = function() return focused end,
  get_window = function(selector) return windows[selector:gsub("^address:", "")] end,
  get_layers = function() return {} end,
  get_config = function(option) return config[option] end,
  on = function(name, callback) events[name] = callback end,
  window_rule = function() end,
  timer = function(callback)
    local timer = { callback = callback, enabled = true }
    function timer:set_enabled(value) self.enabled = value end
    table.insert(timers, timer)
    return timer
  end,
  dispatch = function(callback) callback() end,
  dsp = {
    event = function(text) return function() table.insert(sent, text) end end,
    focus = noop,
    window = {
      alter_zorder = noop, tag = noop,
      move = function(options) return function() options.window.at = { x = options.x, y = options.y } end end,
      resize = function(options) return function() options.window.size = { x = options.x, y = options.y } end end,
    },
  },
}

local geometry = dofile("hypr/window-geometry.lua")
local placement = dofile("hypr/window-snap.lua")
local function send(...) hl.dispatch(hl.dsp.event(table.concat({ ... }, " "))) end
local group_action = loadfile("hypr/snap-groups.lua")(placement, geometry, send)
local inspection = timers[1]

local function tick(times)
  for _ = 1, times or 1 do
    if inspection.enabled then inspection.callback() end
  end
end
local function drain()
  local result = sent
  sent = {}
  return result
end

placement.apply(windows["0xa"], { x = 0, y = 0, width = 800, height = 900 })
placement.apply(windows["0xb"], { x = 800, y = 0, width = 800, height = 900 })
omarchy_spaces_snap_watch({ "0xa", "0xb" })
tick(4)
assert(#drain() == 0, "Un grupo sin cambios no debe avisar nada")

-- El foco sigue en la primera mitad aunque una tercera ventana se eleve.
local other = client("0xc", 900, 360)
local stack = { other, windows["0xb"], windows["0xa"] }
function workspace:get_windows() return stack end
local owners = { ["0xa"] = "0xa", ["0xb"] = "0xa" }
omarchy_spaces_snap_watch({ "0xa", "0xb" }, owners)
assert(drain()[1] == "covers 0xa", "Una ventana detrás del grupo tapó el separador")
focused = windows["0xb"]
events["window.active"]()
assert(#drain() == 0, "Cambiar el foco dentro del grupo interrumpió el arrastre del separador")
focused = windows["0xa"]
events["window.active"]()
geometry.fit(windows["0xa"], geometry.usable_area(monitor), 0)
tick()
assert(drain()[1] == "covers blocked", "La ventana maximizada quedó debajo de su propio tirador")
geometry.fit(windows["0xa"], { x = 0, y = 0, width = 800, height = 900 }, 0)
tick()
assert(drain()[1] == "covers 0xa")
stack = { windows["0xb"], other, windows["0xa"] }
tick()
assert(drain()[1] == "covers blocked", "El separador quedó activo aunque la otra mitad estaba detrás de una ventana")
other.at.x = 620
tick(3)
assert(#drain() == 0, "Mover la ventana ajena sin cambiar el orden volvió a avisar")
other.hidden = true
tick()
assert(drain()[1] == "covers 0xa", "Una ventana minimizada siguió tapando el separador")
other.hidden, other.pinned = false, true
stack = { other, windows["0xb"], windows["0xa"] }
tick()
assert(drain()[1] == "covers blocked", "Se ignoró una ventana fijada")
omarchy_spaces_snap_watch({ "0xa", "0xb" }, owners)
assert(drain()[1] == "covers blocked", "Tras registrar de nuevo el grupo faltó el estado inicial de sus divisores")
other.pinned = false
tick()
assert(drain()[1] == "covers 0xa")

-- Entre dos inspecciones todavía puede llegar un arrastre del tirador anterior.
stack = { windows["0xb"], other, windows["0xa"] }
assert(group_action("resize", {
  { window = windows["0xa"], box = { x = 0, y = 0, width = 700, height = 900 } },
  { window = windows["0xb"], box = { x = 700, y = 0, width = 900, height = 900 } },
}) == "rejected", "Un arrastre tardío movió el grupo cubierto")
assert(windows["0xa"].size.x == 800 and windows["0xb"].at.x == 800)
assert(drain()[1] == "covers blocked")

-- Importan los integrantes reales, aunque quede libre el cuarto cuadrante.
local addresses = { "0xa", "0xb" }
placement.apply(windows["0xa"], { x = 0, y = 0, width = 800, height = 450 })
placement.apply(windows["0xb"], { x = 800, y = 0, width = 800, height = 450 })
for _, address in ipairs({ "0xd", "0xe" }) do
  local member = client(address, 0, 800)
  windows[address] = member
  placement.apply(member, { x = (#addresses - 2) * 800, y = 450, width = 800, height = 450 })
  table.insert(addresses, address)
  owners[address] = "0xa"
  stack = { other }
  for _, participant in ipairs(addresses) do table.insert(stack, windows[participant]) end
  omarchy_spaces_snap_watch(addresses, owners)
  assert(drain()[1] == "covers 0xa", "El grupo completo no recuperó sus separadores")
  table.remove(stack, 1)
  table.insert(stack, 2, other)
  tick()
  assert(drain()[1] == "covers blocked", "Una ventana intercalada dejó separadores en los cuadrantes")
  table.remove(stack, 2)
  table.remove(stack)
  tick()
  assert(#drain() == 0, "Se mostraron divisores antes de recuperar el último integrante")
end
placement.apply(windows["0xa"], { x = 0, y = 0, width = 800, height = 900 })
placement.apply(windows["0xb"], { x = 800, y = 0, width = 800, height = 900 })
omarchy_spaces_snap_watch({ "0xa", "0xb" })
drain()

-- Mientras el borde se sigue moviendo no se avisa. Quieto, un solo aviso.
windows["0xa"].size.x = 500
tick(2)
windows["0xa"].size.x = 412
tick(2)
assert(#drain() == 0, "Avisó antes de que la ventana quedara quieta")
tick(1)
local notices = drain()
assert(#notices == 1 and notices[1] == "adjusted 0xa 0 0 412 900", "Aviso inesperado: " .. tostring(notices[1]))
tick(5)
assert(#drain() == 0, "Repitió el aviso de la misma forma")

-- Al adoptar, las dos ventanas quedan encajadas y el vigilante vuelve a callar.
local result = group_action("adopt", {
  { window = windows["0xa"], box = { x = 0, y = 0, width = 400, height = 900 } },
  { window = windows["0xb"], box = { x = 400, y = 0, width = 1200, height = 900 } },
})
assert(result == "applied", "La adopción fue rechazada")
assert(windows["0xa"].size.x == 400 and windows["0xb"].at.x == 400 and windows["0xb"].size.x == 1200)
assert(placement.current(windows["0xa"]) and placement.current(windows["0xb"]))
tick(5)
assert(#drain() == 0, "El grupo adoptado volvió a avisar")

-- Abrir la grilla publica en el acto la forma que todavía se está asentando.
windows["0xb"].at.x = 520
tick(1)
events["layer.opened"]({ namespace = "omarchy-spaces-overview" })
notices = drain()
assert(#notices == 1 and notices[1]:match("^adjusted 0xb 520 "), "La grilla no recibió la forma nueva")

-- Volver a vigilar el mismo grupo conserva la ventana que se está asentando.
omarchy_spaces_snap_watch({ "0xa", "0xb" })
assert(#drain() == 0, "Volver a vigilar disolvió una ventana que solo cambió de tamaño")

-- Al soltar un redimensionado en la misma forma que se avisó durante una
-- pausa, Spaces pide volver a evaluarla y recibe la forma otra vez.
drain()
tick(5)
assert(#drain() == 0)
omarchy_spaces_snap_recheck("0xb")
tick(2)
assert(#drain() == 0, "Volvió a avisar antes de que la forma se asentara")
tick(1)
notices = drain()
assert(#notices == 1 and notices[1]:match("^adjusted 0xb 520 "), "No se volvió a evaluar al soltar")
omarchy_spaces_snap_recheck("0xc")

-- Salir del escritorio o pasar a pantalla completa sí rompe el grupo en el acto.
windows["0xb"].fullscreen = 1
tick(1)
notices = drain()
assert(#notices == 1 and notices[1] == "detached 0xb", "No se disolvió la ventana en pantalla completa")
assert(group_action("adopt", {
  { window = windows["0xa"], box = { x = 0, y = 0, width = 400, height = 900 } },
  { window = windows["0xb"], box = { x = 400, y = 0, width = 1200, height = 900 } },
}) == "rejected", "Se adoptó una ventana que ya no pertenece al grupo")


-- Una aplicación exige un ancho mínimo tras cambiar de contenido. Una
-- adopción fallida debe conservar incluso el ajuste manual del primer cliente.
windows["0xb"].fullscreen = 0
windows["0xa"].size.x = 620
windows["0xb"].at.x = 400
local resize = hl.dsp.window.resize
hl.dsp.window.resize = function(options)
  if options.window == windows["0xb"] then options.x = math.max(options.x, 1100) end
  return resize(options)
end
assert(group_action("adopt", {
  { window = windows["0xa"], box = { x = 0, y = 0, width = 600, height = 900 } },
  { window = windows["0xb"], box = { x = 600, y = 0, width = 1000, height = 900 } },
}) == "rejected")
assert(windows["0xa"].size.x == 620 and windows["0xb"].size.x == 1200 and windows["0xb"].at.x == 400,
  "La adopción rechazada dejó parte del grupo redimensionado")
assert(not placement.current(windows["0xa"]) and placement.current(windows["0xb"]))
print("snap_groups_test: ok")
