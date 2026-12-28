local options = assert(loadfile("hypr/window-options.lua"))
local defaults = options()
assert(defaults.border_size == 1 and defaults.halo_opacity == 9 and defaults.floating_only)
assert(options({ halo_opacity = 6 }).floating_only)
assert(not options({ floating_only = false }).floating_only)
assert(options({ floating_only = true }).floating_only)
for _, value in ipairs({ -1, 1.5, "2", false }) do
  assert(not pcall(options, { border_size = value }))
  assert(not pcall(options, { halo_opacity = value }))
end
assert(not pcall(options, { halo_opacity = 101 }))
assert(not pcall(options, { border_size = 21 }))
assert(not pcall(options, { floating_only = "false" }))
assert(not pcall(options, { focus_follows_mouse = 1 }))

-- El foco por clic se aplica salvo que se pida conservar el de Omarchy.
local mouse_focus = assert(loadfile("hypr/mouse-focus.lua"))
local mouse_config
hl = { config = function(values) mouse_config = values end }
mouse_focus(options({ focus_follows_mouse = true }))
assert(mouse_config == nil)
mouse_focus(defaults)
assert(mouse_config.input.follow_mouse == 0 and mouse_config.cursor.no_warps)

-- Simular solo la API externa de Hyprland y el cargador de modos de Omarchy.
local rules, events, removed, commands = {}, {}, {}, {}
local config, applied, pinned, generalBorder
o = {}
o.rebind = function(key, _, action) if key == "SUPER + O" then pinned = action end end
hl = {
  dsp = { window = { pin = function() return "pin" end } },
  window_rule = function(rule) rules[rule.match.tag] = rule end,
  get_config = function() return { colors = { 0xff7aa2f7 } } end,
  config = function(values)
    config = values
    generalBorder = values.general.border_size or generalBorder
  end,
  unbind = function(shortcut) removed[shortcut] = true end,
  on = function(event, handler) events[event] = handler end,
  exec_cmd = function(command) table.insert(commands, command) end,
}
local focus = assert(loadfile("hypr/focus-highlight.lua"))
focus(defaults)
assert(config.general.col.active_border == "#97c9ff")
assert(config.decoration.shadow.color == "rgba(97c9ff17)")
assert(generalBorder == 1 and rules["omarchy-floating-workspace"].border_size == 1)
assert(rules["omarchy-titlebar"].match.focus and rules["omarchy-titlebar"].match.float)
focus(options({ border_size = 0, halo_opacity = 0 }))
assert(config.decoration.shadow.color == "rgba(97c9ff00)")
assert(generalBorder == 0 and rules["omarchy-titlebar"].border_size == 0)
hl.get_config = function() return { colors = { "0xFF81A1C1" } } end
focus(options({ border_size = 5, halo_opacity = 100 }))
assert(config.decoration.shadow.color == "rgba(a0c8efff)")
assert(rules["omarchy-floating-workspace"].border_size == 5)

local geometry = dofile("hypr/window-geometry.lua")
hl.get_config = function(option) return option == "general.border_size" and 2 or 0 end
local area = { x = 0, y = 0, width = 1000, height = 800 }
local left = geometry.tiled_box(area, "start")
local right = geometry.tiled_box(area, "end")
assert(left.x == 5 and left.width == 490 and right.x == 505 and right.width == 490)
assert(geometry.tiling_gaps().border == 5)

local policy = assert(loadfile("hypr/workspace-policy.lua"))
policy(false)
assert(not next(removed))
omarchy_spaces_cycle_layout("")
assert(commands[1] == "omarchy-hyprland-workspace-layout-toggle")
package.preload["default.hypr.workspace-modes"] = function()
  o.workspace_mode = function(spec) applied = spec end
end
policy(true)
assert(applied.default == "floating" and pinned == "pin")
o.workspace_mode({ default = "scrolling" })
o.workspace_mode({ workspace = "1", mode = "dwindle" })
assert(applied.default == "floating")
for _, key in ipairs({ "SUPER + L", "SUPER + ALT + L", "XF86Display", "SUPER + T", "SUPER + J", "SUPER + CTRL + F" }) do
  assert(removed[key])
end
assert(not removed["SUPER + F"] and not removed["SUPER + Z"])
events["config.reloaded"]()
assert(not pcall(o.workspace_mode, { workspace = "1", mode = "scrolling" }))
assert(not pcall(o.workspace_mode, { default = "dwindle" }))
omarchy_spaces_cycle_layout("HDMI-A-1")
assert(#commands == 1)
o.workspace_mode({ workspace = "2", mode = "floating" })
assert(applied.workspace == "2")
print("Preferencias de ventanas y escritorios verificadas")
