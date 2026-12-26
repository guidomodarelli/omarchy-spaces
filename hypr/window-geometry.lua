-- Mitades y cuadrantes deben coincidir con lib/snap-layouts.mjs. Probar ambos en tests/snap-geometry.test.mjs.
local geometry = {}

-- Some terminals round requested sizes to whole character cells.
geometry.size_tolerance = 24

function geometry.usable_area(monitor)
  local width = math.floor(monitor.width / monitor.scale)
  local height = math.floor(monitor.height / monitor.scale)
  if (monitor.transform or 0) % 2 == 1 then
    width, height = height, width
  end

  local reserved = monitor.reserved or {}
  return {
    x = monitor.x + (reserved.left or 0),
    y = monitor.y + (reserved.top or 0),
    width = width - (reserved.left or 0) - (reserved.right or 0),
    height = height - (reserved.top or 0) - (reserved.bottom or 0),
  }
end

local centered_ratio = 0.8
function geometry.centered_box(area)
  local width = math.floor(area.width * centered_ratio)
  local height = math.floor(area.height * centered_ratio)
  return {
    x = area.x + math.floor((area.width - width) / 2),
    y = area.y + math.floor((area.height - height) / 2),
    width = width,
    height = height,
  }
end

local tiling_gap_options = { outer = "general.gaps_out", inner = "general.gaps_in" }
local border_size_option = "general.border_size"

-- Hyprland returns CSS-style gaps as { top, right, bottom, left }; older configs may return one number.
local function read_gaps(option)
  local value = hl.get_config(option)
  if type(value) == "table" then
    return {
      top = tonumber(value.top) or 0, right = tonumber(value.right) or 0,
      bottom = tonumber(value.bottom) or 0, left = tonumber(value.left) or 0,
    }
  end
  local size = tonumber(value) or 0
  return { top = size, right = size, bottom = size, left = size }
end

--- Reads the tiling gaps and border so floating layouts can match tiled windows.
-- @return table { outer = gaps, inner = gaps, border = number }
function geometry.tiling_gaps()
  return {
    outer = read_gaps(tiling_gap_options.outer),
    inner = read_gaps(tiling_gap_options.inner),
    border = math.max(o.spaces_focus_border or 0, tonumber(hl.get_config(border_size_option)) or 0),
  }
end

-- Places one axis like a tiled window: outer gaps at the monitor edges, inner gaps between
-- neighbouring halves and the border inside that box. `side` is "start", "end" or nil (whole axis).
local function tile_axis(start, length, before, after, inner_before, inner_after, border, side)
  local inner_length = length - before - after
  local half = math.floor(inner_length / 2)
  local position, size = start + before, inner_length
  if side == "start" then
    size = half - inner_after
  elseif side == "end" then
    position, size = position + half + inner_before, inner_length - half - inner_before
  end
  return position + border, math.max(1, size - 2 * border)
end

--- Box for a window that fills a half, a quadrant or the whole usable area with tiling gaps.
-- @param area table usable area from geometry.usable_area
-- @param horizontal string|nil "start" (left), "end" (right) or nil (full width)
-- @param vertical string|nil "start" (top), "end" (bottom) or nil (full height)
-- @param gaps table|nil result of geometry.tiling_gaps; read from Hyprland when nil
function geometry.tiled_box(area, horizontal, vertical, gaps)
  gaps = gaps or geometry.tiling_gaps()
  local x, width = tile_axis(area.x, area.width, gaps.outer.left, gaps.outer.right,
    gaps.inner.left, gaps.inner.right, gaps.border, horizontal)
  local y, height = tile_axis(area.y, area.height, gaps.outer.top, gaps.outer.bottom,
    gaps.inner.top, gaps.inner.bottom, gaps.border, vertical)
  return { x = x, y = y, width = width, height = height }
end

function geometry.set(window, box)
  local resize = hl.dsp.window.resize({ window = window, x = box.width, y = box.height, relative = false })
  local move = hl.dsp.window.move({ window = window, x = box.x, y = box.y, relative = false })
  hl.dispatch(resize)
  hl.dispatch(move)
  -- Hyprland redimensiona desde el centro. Al cruzar el origen con un
  -- incremento impar puede redondear medio píxel hacia afuera en cada borde.
  -- Corregir solo ese desfase, ya en destino y antes del siguiente cuadro.
  local size = window.size
  if size.x == box.width + 1 or size.y == box.height + 1 then
    hl.dispatch(resize)
    hl.dispatch(move)
  end
  if o.spaces_update_frame then o.spaces_update_frame(window) end
end

function geometry.titlebar(window)
  if hl.plugin and hl.plugin.hyprbars and o.has_tag(window, "omarchy-titlebar") then
    return tonumber(hl.get_config("plugin.hyprbars.bar_height")) or 0
  end
  return 0
end

function geometry.fit(window, area, titlebar)
  geometry.set(window, {
    x = area.x, y = area.y + titlebar,
    width = area.width, height = math.max(1, area.height - titlebar),
  })
end

--- Whether a floating window still fills `area` as geometry.fit left it, within size_tolerance.
-- Toggles use it to tell a window they placed from one moved since, whose saved geometry is stale.
-- @param window table Hyprland window
-- @param area table box given to geometry.fit
-- @param titlebar number title bar height given to geometry.fit
function geometry.fills(window, area, titlebar)
  if not window.floating or (window.fullscreen or 0) ~= 0 then return false end
  local function near(value, target) return math.abs(value - target) <= geometry.size_tolerance end
  return near(window.at.x, area.x) and near(window.at.y, area.y + titlebar)
    and near(window.size.x, area.width) and near(window.size.y, math.max(1, area.height - titlebar))
end

function geometry.capture(window)
  return {
    x = window.at.x, y = window.at.y, width = window.size.x, height = window.size.y,
    floating = window.floating, fullscreen = window.fullscreen or 0, client = window.fullscreen_client or 0,
  }
end

function geometry.ensure_floating(window)
  if (window.fullscreen or 0) ~= 0 then
    hl.dispatch(hl.dsp.window.fullscreen_state({ window = window, internal = 0, client = 0 }))
  end
  if not window.floating then
    hl.dispatch(hl.dsp.window.float({ window = window, action = "on" }))
  end
end

function geometry.restore(window, original)
  if original.floating then
    geometry.set(window, original)
  else
    hl.dispatch(hl.dsp.window.float({ window = window, action = "off" }))
  end
  if original.fullscreen ~= 0 then
    hl.dispatch(hl.dsp.window.fullscreen_state({ window = window, internal = original.fullscreen, client = original.client }))
  end
end

return geometry
