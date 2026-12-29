local monitor = { x = 0, y = 0, width = 1920, height = 1080, scale = 1, reserved = { top = 26 } }
local window = { address = "0x1", at = { x = 100, y = 130 }, size = { x = 720, y = 480 },
  fullscreen = 0, floating = true, mapped = true, monitor = monitor }
local keys, events, rules, tags = {}, {}, {}, {}
local inspect

-- El compositor redimensiona desde el centro y redondea los dos límites
-- por separado. Reproducir el cruce del origen en el borde externo del test.
local function rounded(value)
  return value < 0 and math.ceil(value - 0.5) or math.floor(value + 0.5)
end
local function resized(position, previous, length)
  local start = position - (length - previous) / 2
  return rounded(start), rounded(start + length) - rounded(start)
end
-- Same shape Hyprland returns: CSS gaps as tables, border and title bar as numbers.
local config = {
  ["general.gaps_out"] = { top = 10, right = 10, bottom = 10, left = 10 },
  ["general.gaps_in"] = { top = 5, right = 5, bottom = 5, left = 5 },
  ["general.border_size"] = 2,
  ["plugin.hyprbars.bar_height"] = 30,
}

o = {
  has_tag = function(_, name) return name == "omarchy-titlebar" or tags[name] == true end,
  rebind = function(key, _, callback) keys[key] = callback end,
}

hl = {
  get_active_window = function() return window end,
  get_windows = function() return { window } end,
  get_config = function(option) return config[option] end,
  plugin = { hyprbars = true },
  on = function(name, callback) events[name] = callback end,
  window_rule = function(rule) rules[rule.name] = rule end,
  workspace_rule = function(rule) rules[rule.workspace] = rule end,
  timer = function(callback, options)
    if options.type == "oneshot" then callback() return end
    inspect = { callback = callback, set_enabled = function(self, enabled) self.enabled = enabled end }
    return inspect
  end,
  dispatch = function(callback) callback() end,
  dsp = { window = {
    tag = function(options)
      return function()
        tags[options.tag:sub(2)] = options.tag:sub(1, 1) == "+"
        window.tags = {}
        for tag, enabled in pairs(tags) do
          if enabled then table.insert(window.tags, tag) end
        end
      end
    end,
    move = function(options) return function() window.at = { x = options.x, y = options.y } end end,
    resize = function(options)
      return function()
        window.at.x, window.size.x = resized(window.at.x, window.size.x, options.x)
        window.at.y, window.size.y = resized(window.at.y, window.size.y, options.y)
      end
    end,
    float = function(options) return function() window.floating = options.action == "on" end end,
    fullscreen = function(options)
      return function() window.fullscreen = options.action == "unset" and 0 or 1 end
    end,
  } },
}

dofile("hypr/floating-full-width.lua")
dofile("hypr/window-snap.lua")
dofile("hypr/window-center.lua")

local function expect(x, y, width, height)
  assert(window.floating and window.fullscreen == 0)
  local full = width == monitor.width and height == monitor.height - (monitor.reserved.top or 0) - 30
  assert(inspect.enabled == full)
  assert((tags["spaces-full-width"] == true) == full)
  assert(window.at.x == x and window.at.y == y and window.size.x == width and window.size.y == height)
end

keys["SUPER + ALT + F"]()
expect(0, 56, 1920, 1024)
keys["SUPER + ALT + F"]()
expect(100, 130, 720, 480)

-- Al recargar los plugins la barra deja de reservar su altura. El monitor
-- vuelve a reservarla más tarde, incluso con una medida distinta.
keys["SUPER + ALT + F"]()
monitor.reserved.top = 0
inspect.callback()
expect(0, 30, 1920, 1050)
monitor.reserved.top = 32
inspect.callback()
expect(0, 62, 1920, 1018)
monitor.reserved.top = 26
keys["SUPER + ALT + F"]()
expect(100, 130, 720, 480)

-- Una recarga simultánea de Hyprland no debe olvidar el maximizado.
keys["SUPER + ALT + F"]()
monitor.reserved.top = 0
events["config.unload"]()
dofile("hypr/floating-full-width.lua")
events["config.reloaded"]()
expect(0, 30, 1920, 1050)
monitor.reserved.top = 26
inspect.callback()
expect(0, 56, 1920, 1024)
keys["SUPER + ALT + F"]()
expect(100, 130, 720, 480)

-- Un video a pantalla completa suspende el tamaño flotante. Hyprland
-- devuelve el tamaño anterior aunque la barra haya cambiado mientras tanto.
for _, reload in ipairs({ false, true }) do
  keys["SUPER + ALT + F"]()
  window.fullscreen = 2
  window.at, window.size = { x = 0, y = 0 }, { x = 1920, y = 1080 }
  events["window.fullscreen"](window)
  inspect.callback()
  monitor.reserved.top = 32
  if reload then
    events["config.unload"]()
    dofile("hypr/floating-full-width.lua")
    events["config.reloaded"]()
  end
  assert(window.at.y == 0 and window.size.y == 1080)
  window.fullscreen = 0
  window.at, window.size = { x = 0, y = 56 }, { x = 1920, y = 1024 }
  events["window.fullscreen"](window)
  expect(0, 62, 1920, 1018)
  keys["SUPER + ALT + F"]()
  expect(100, 130, 720, 480)
  monitor.reserved.top = 26
end

-- Si además se movió la ventana, respetar la nueva ubicación.
keys["SUPER + ALT + F"]()
window.at, window.size = { x = 100, y = 130 }, { x = 720, y = 480 }
monitor.reserved.top = 0
inspect.callback()
expect(100, 130, 720, 480)
monitor.reserved.top = 26

-- La pantalla completa puede ocultar un cambio manual al recargar.
monitor.reserved.top = 26.0
keys["SUPER + ALT + F"]()
window.fullscreen = 2
window.at, window.size = { x = 0, y = 0 }, { x = 1920, y = 1080 }
events["window.fullscreen"](window)
events["config.unload"]()
dofile("hypr/floating-full-width.lua")
events["config.reloaded"]()
window.fullscreen = 0
window.at, window.size = { x = 100, y = 130 }, { x = 720, y = 480 }
events["window.fullscreen"](window)
expect(100, 130, 720, 480)

-- Si la recarga se adelanta al temporizador, tampoco deshacer un arrastre.
keys["SUPER + ALT + F"]()
window.at, window.size = { x = 100, y = 130 }, { x = 720, y = 480 }
events["config.unload"]()
dofile("hypr/floating-full-width.lua")
events["config.reloaded"]()
expect(100, 130, 720, 480)

-- La terminal redondea a celdas sin alejarse del origen útil.
keys["SUPER + ALT + F"]()
window.size = { x = 1916, y = 1016 }
inspect.callback()
assert(tags["spaces-full-width"], "El redondeo de celdas devolvió el borde")
keys["SUPER + ALT + F"]()
expect(100, 130, 720, 480)

-- Un arrastre seguido del atajo puede adelantarse al próximo control.
keys["SUPER + ALT + F"]()
window.at, window.size = { x = 120, y = 150 }, { x = 710, y = 460 }
keys["SUPER + ALT + F"]()
expect(0, 56, 1920, 1024)
keys["SUPER + ALT + F"]()
expect(120, 150, 710, 460)
window.at, window.size = { x = 100, y = 130 }, { x = 720, y = 480 }

-- Una ventana que ya ocupaba la pantalla no trae tamaño guardado.
window.at, window.size = { x = 0, y = 56 }, { x = 1920, y = 1024 }
events["config.reloaded"]()
expect(0, 56, 1920, 1024)
keys["SUPER + ALT + F"]()
expect(192, 161, 1536, 813)
window.at, window.size = { x = -14, y = 130 }, { x = 720, y = 480 }
keys["SUPER + ALT + F"]()
dofile("hypr/floating-full-width.lua")
events["config.reloaded"]()
keys["SUPER + ALT + F"]()
expect(-14, 130, 720, 480)

local rule = rules["spaces-full-width"]
assert(rule.border_size == 0 and rule.rounding == 0 and rule.no_shadow)
assert(rules["f[1]"].gaps_out == 0)
keys["SUPER + ALT + F"]()
window.at.x = 3
inspect.callback()
assert(not inspect.enabled and not tags["spaces-full-width"])
window.at, window.size = { x = 100, y = 130 }, { x = 720, y = 480 }

window.fullscreen = 1
events["window.fullscreen"](window)
expect(0, 56, 1920, 1024)
window.fullscreen = 1
events["window.fullscreen"](window)
expect(100, 130, 720, 480)

-- A window moved off full width by other means is maximized again rather than
-- sent back to the geometry saved before the first maximize.
keys["SUPER + ALT + F"]()
expect(0, 56, 1920, 1024)
keys["SUPER + LEFT"]()
expect(12, 68, 941, 1000)
window.fullscreen = 1
events["window.fullscreen"](window)
expect(0, 56, 1920, 1024)
window.fullscreen = 1
events["window.fullscreen"](window)
expect(12, 68, 941, 1000)
-- Snapping back restores what the window had before the snap: full width.
keys["SUPER + LEFT"]()
expect(0, 56, 1920, 1024)
window.at, window.size = { x = 100, y = 130 }, { x = 720, y = 480 }

keys["SUPER + LEFT"]()
expect(12, 68, 941, 1000)
keys["SUPER + UP"]()
expect(12, 68, 941, 478)
keys["SUPER + RIGHT"]()
expect(967, 68, 941, 478)
keys["SUPER + RIGHT"]()
expect(967, 68, 941, 1000)
keys["SUPER + LEFT"]()
expect(12, 68, 941, 1000)
keys["SUPER + LEFT"]()
expect(100, 130, 720, 480)
keys["SUPER + UP"]()
expect(12, 68, 1896, 478)
keys["SUPER + UP"]()
expect(100, 130, 720, 480)
keys["SUPER + LEFT"]()
keys["SUPER + DOWN"]()
expect(12, 590, 941, 478)
keys["SUPER + UP"]()
expect(12, 68, 941, 478)
keys["SUPER + UP"]()
expect(12, 68, 1896, 478)
keys["SUPER + UP"]()
expect(100, 130, 720, 480)

window.floating = false
keys["SUPER + RIGHT"]()
expect(967, 68, 941, 1000)
keys["SUPER + UP"]()
expect(967, 68, 941, 478)
keys["SUPER + RIGHT"]()
expect(967, 68, 941, 1000)
keys["SUPER + RIGHT"]()
assert(not window.floating)

keys["SUPER + ALT + C"]()
expect(410, 201, 1100, 734)
keys["SUPER + ALT + C"]()
assert(not window.floating)

window.floating = true
window.at = { x = 100, y = 130 }
window.size = { x = 720, y = 480 }
keys["SUPER + ALT + C"]()
expect(410, 201, 1100, 734)
keys["SUPER + ALT + C"]()
expect(100, 130, 720, 480)

-- A centered window moved elsewhere is centered again, not restored.
keys["SUPER + ALT + C"]()
expect(410, 201, 1100, 734)
keys["SUPER + RIGHT"]()
expect(967, 68, 941, 1000)
keys["SUPER + ALT + C"]()
expect(410, 201, 1100, 734)
keys["SUPER + ALT + C"]()
expect(967, 68, 941, 1000)

-- Monitor vertical a escala doble, sin barra de título. El panel reduce
-- el espacio para centrar, pero la apertura usa todo el monitor lógico.
monitor.width, monitor.height, monitor.scale, monitor.transform = 2880, 1800, 2, 1
hl.plugin.hyprbars = nil
keys["SUPER + ALT + C"]()
expect(162, 353, 576, 760)
keys["SUPER + ALT + C"]()
expect(967, 68, 941, 1000)
monitor.width, monitor.height, monitor.scale, monitor.transform = 1920, 1080, 1, 0
hl.plugin.hyprbars = true

-- Single-number gaps (older configs) are still honoured.
config["general.gaps_out"], config["general.gaps_in"] = 10, 5
window.floating, window.at, window.size = true, { x = 100, y = 130 }, { x = 720, y = 480 }
keys["SUPER + RIGHT"]()
expect(967, 68, 941, 1000)
keys["SUPER + RIGHT"]()
expect(100, 130, 720, 480)

-- De una mitad lateral impar a la fila superior de ancho par, con el
-- centro todavía cerca del origen tras soltar la barra de título.
monitor.width, monitor.height, monitor.reserved = 1600, 960, {}
window.at, window.size = { x = 92, y = 36 }, { x = 781, y = 906 }
keys["SUPER + UP"]()
expect(12, 42, 1576, 431)

print("Geometría flotante con gaps de tiling, centrado, restauración y cuadrantes verificados.")
