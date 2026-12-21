local placement, geometry, send = ...

-- window.update_state solo avisa de cambios de fijación o flotación.
-- Comparar localmente solo las ventanas agrupadas. No hay consultas IPC
-- periódicas, y sin grupos el temporizador queda apagado.
local watched = {}
-- Un borde arrastrado a mano cambia en cada cuadro. Avisar la forma final
-- recién cuando se mantiene quieta, para que Spaces decida si el grupo la adopta.
local settling = {}
local settle_ticks = 3
local inspection

local function forget(address)
  watched[address] = nil
  settling[address] = nil
end

local function inspect(now)
  for address, window in pairs(watched) do
    if placement.current(window) then
      settling[address] = nil
    elseif not placement.owned(window) then
      forget(address)
      send("detached", address)
    else
      local frame = placement.frame(window)
      local shape = table.concat({ frame.x, frame.y, frame.width, frame.height }, " ")
      local state = settling[address]
      if not state or state.shape ~= shape then
        state = { shape = shape, ticks = 0 }
        settling[address] = state
      end
      state.ticks = state.ticks + 1
      if not state.sent and (now or state.ticks >= settle_ticks) then
        state.sent = true
        send("adjusted", address, frame.x, frame.y, frame.width, frame.height)
      end
    end
  end
  if not next(watched) then inspection:set_enabled(false) end
end
inspection = hl.timer(function() inspect(false) end, { timeout = 250, type = "repeat" })
inspection:set_enabled(false)

function _G.omarchy_spaces_snap_watch(addresses)
  local previous = settling
  watched, settling = {}, {}
  for _, address in ipairs(addresses) do
    if address:match("^0x%x+$") then
      local window = hl.get_window("address:" .. address)
      if window and placement.owned(window) then
        watched[address] = window
        settling[address] = previous[address]
      else send("detached", address) end
    end
  end
  inspection:set_enabled(next(watched) ~= nil)
end

-- Al soltar un redimensionado, la forma final puede ser la misma que se
-- avisó durante una pausa del gesto. Volver a evaluarla desde cero.
function _G.omarchy_spaces_snap_recheck(address)
  if not watched[address] then return end
  settling[address] = nil
  inspection:set_enabled(true)
end

hl.on("window.close", function(window)
  forget(window.address)
  if not next(watched) then inspection:set_enabled(false) end
end)
-- La grilla muestra los grupos tal como quedaron: no esperar a que se asiente.
hl.on("layer.opened", function(layer)
  if layer.namespace == "omarchy-spaces-overview" then inspect(true) end
end)

local function available(matches)
  for _, match in ipairs(matches) do
    if not placement.current(match.window) then
      send("detached", match.window.address)
      return false
    end
  end
  return true
end

-- Al devolver el teclado, Hyprland vuelve a elevar la ventana anterior.
-- Esperar ese commit de Wayland antes de elevar el conjunto en un solo paso.
local function activate(matches)
  for _, layer in ipairs(hl.get_layers({ namespace = "omarchy-spaces-overview" })) do
    if layer.mapped and layer.keyboard_interactivity ~= 0 then return "waiting" end
  end
  local last = matches[#matches].window
  hl.dispatch(hl.dsp.focus({ window = last }))
  if hl.get_active_window() ~= last then return "rejected" end
  for _, match in ipairs(matches) do
    hl.dispatch(hl.dsp.window.alter_zorder({ window = match.window, mode = "top" }))
  end
  return "applied"
end

-- Animar cada píxel deja el borde de la ventana varios cuadros detrás del
-- puntero. Limitar la excepción a los clientes que están cambiando de tamaño.
local resizing_tag = "omarchy-spaces-resizing"
hl.window_rule({ name = resizing_tag, match = { tag = resizing_tag }, no_anim = true })
local resizing = {}
local settle
local function finish_resize()
  settle:set_enabled(false)
  for _, window in pairs(resizing) do
    if window.mapped then hl.dispatch(hl.dsp.window.tag({ window = window, tag = "-" .. resizing_tag })) end
  end
  resizing = {}
end
settle = hl.timer(finish_resize, { timeout = 90, type = "repeat" })
settle:set_enabled(false)
hl.on("config.unload", finish_resize)

local function resize(matches)
  local focused = hl.get_active_window()
  local member = false
  for _, match in ipairs(matches) do
    if match.window == focused then member = true end
  end
  if not member then return "rejected" end
  local changed = {}
  for _, match in ipairs(matches) do
    local window = match.window
    if placement.needs_resize(window, match.box) then
      if not resizing[window.address] then
        resizing[window.address] = window
        hl.dispatch(hl.dsp.window.tag({ window = window, tag = "+" .. resizing_tag }))
      end
      settle:set_enabled(true)
      table.insert(changed, { window = window, previous = placement.resize(window, match.box) })
      -- Si una aplicación exige más espacio, volver al último reparto
      -- aceptado completo antes de que Hyprland dibuje el siguiente cuadro.
      if not geometry.fills(window, match.box, geometry.titlebar(window)) then
        for _, item in ipairs(changed) do placement.resize(item.window, item.previous) end
        return "rejected"
      end
    end
  end
  return "applied"
end

-- Encaja cada ventana en su zona del diseño adoptado, también la que se
-- ajustó a mano aunque Spaces le haya devuelto la misma zona.
local function adopt(matches)
  for _, match in ipairs(matches) do
    if not placement.owned(match.window) then
      send("detached", match.window.address)
      return "rejected"
    end
  end
  for _, match in ipairs(matches) do
    local window = match.window
    if not placement.current(window) or placement.needs_resize(window, match.box) then
      placement.resize(window, match.box)
      if not geometry.fills(window, match.box, geometry.titlebar(window)) then return "rejected" end
    end
    settling[window.address] = nil
  end
  return "applied"
end

return function(action, matches)
  if #matches < 2 then return "rejected" end
  if action == "adopt" then return adopt(matches) end
  if not available(matches) then return "rejected" end
  if action == "activate" then return activate(matches) end
  if action == "resize" then return resize(matches) end
  return "rejected"
end
