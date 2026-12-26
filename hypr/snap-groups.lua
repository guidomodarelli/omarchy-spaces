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

-- El foco puede seguir en una mitad aunque otra ventana esté por encima.
-- Hyprland enumera las flotantes de atrás hacia delante. Enviar solo las
-- cajas que pueden tapar al grupo activo, en coordenadas locales del monitor.
local owners, last_coverage = {}, nil
local function report_coverage()
  local active = hl.get_active_window()
  local owner = active and owners[active.address]
  if not owner or not watched[active.address] or not active.workspace or not active.monitor then
    last_coverage = nil
    return
  end
  local monitor = active.monitor
  local frames = { active.address }
  local border = geometry.tiling_gaps().border
  local above = false
  for _, window in ipairs(active.workspace:get_windows()) do
    if window.mapped and not window.hidden then
      if owners[window.address] == owner then
        -- Si una mitad se maximiza, retirar el tirador antes de que termine
        -- la espera que distingue una edición manual de un nuevo reparto.
        if not placement.current(window) then
          frames = { "blocked" }
          break
        end
        above = true
      elseif window.pinned or (window.fullscreen or 0) ~= 0 or (above and window.floating) then
        local box = placement.frame(window)
        table.insert(frames, table.concat({ box.x - monitor.x - border, box.y - monitor.y - border,
          box.width + 2 * border, box.height + 2 * border }, " "))
      end
    end
  end
  local coverage = table.concat(frames, " ")
  if coverage ~= last_coverage then
    last_coverage = coverage
    send("covers", coverage)
  end
end
hl.on("window.active", report_coverage)
hl.on("window.pin", report_coverage)
hl.on("window.update_rules", function(window)
  if window and watched[window.address] then report_coverage() end
end)
hl.on("window.fullscreen", report_coverage)

local function forget(address)
  watched[address] = nil
  settling[address] = nil
end

local function inspect(now)
  report_coverage()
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

function _G.omarchy_spaces_snap_watch(addresses, groups)
  owners, last_coverage = groups or {}, nil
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
  report_coverage()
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

-- Si una aplicación exige más espacio, deshacer todas las operaciones
-- antes de dibujar el siguiente cuadro, también al adoptar un cambio manual.
local function resize(matches, adopting)
  local undo = {}
  for _, match in ipairs(matches) do
    local window = match.window
    if (adopting and not placement.current(window)) or placement.needs_resize(window, match.box) then
      if not adopting then
        if not resizing[window.address] then
          resizing[window.address] = window
          hl.dispatch(hl.dsp.window.tag({ window = window, tag = "+" .. resizing_tag }))
        end
        settle:set_enabled(true)
      end
      table.insert(undo, placement.resize(window, match.box))
      if not geometry.fills(window, match.box, geometry.titlebar(window)) then
        for i = #undo, 1, -1 do undo[i]() end
        return "rejected"
      end
    end
  end
  for _, match in ipairs(matches) do settling[match.window.address] = nil end
  return "applied"
end

local function adopt(matches)
  for _, match in ipairs(matches) do
    if not placement.owned(match.window) then
      send("detached", match.window.address)
      return "rejected"
    end
  end
  return resize(matches, true)
end

return function(action, matches)
  if #matches < 2 then return "rejected" end
  if action == "adopt" then return adopt(matches) end
  if not available(matches) then return "rejected" end
  if action == "activate" then return activate(matches) end
  if action == "resize" then
    local focused = hl.get_active_window()
    for _, match in ipairs(matches) do
      if match.window == focused then return resize(matches, false) end
    end
  end
  return "rejected"
end
