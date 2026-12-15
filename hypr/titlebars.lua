-- Window titlebars like on a Mac: three round buttons on the left (close,
-- minimize, maximize, in red, yellow and green) that show their symbol on
-- hover, and the app icon and title after the buttons. Omarchy's "tile" button goes away: Super + T
-- still tiles a window.
--
-- Omarchy draws the titlebars of floating desktops with its hyprbars plugin
-- (default/hypr/workspace-modes.lua) once the whole config has loaded, and the
-- plugin has no way to remove a button. So, before that, this wraps
-- add_button: Omarchy's buttons are kept aside and, when the three that stay
-- are known, they are added in the Mac's order and colors, with the actions
-- Omarchy gave them.
local titlebars_plugin = "/usr/lib/omarchy-hyprland-titlebars/titlebars.so"

-- Order from left to right, and the color of each button (macOS 26).
-- symbol_color: the dark tint of its color that the Mac uses for the symbol
-- shown on hover. The plugin draws close and minimize like the Mac (an x and
-- a dash); for the green one, the Mac's two diagonal arrows go as text, with
-- the Nerd Font's arrow-top-left-bottom-right (the plugin has no such shape).
local mac_buttons = {
  { shape = "close", color = "rgb(ff5f57)", symbol_color = "rgb(4d0000)" },
  { shape = "minimize", color = "rgb(febc2e)", symbol_color = "rgb(985700)" },
  { shape = "maximize", color = "rgb(28c840)", symbol_color = "rgb(0a5f00)", symbol = utf8.char(0xF0E76) },
}
-- Window corners like on a Mac: round and continuous (squircle). An Omarchy
-- corners choice (sharp or rounded, from its menu) loads later and wins.
hl.config({ decoration = { rounding = 12, rounding_power = 2.5 } })
local button_size = 14

local file = io.open(titlebars_plugin, "r")
if not file then return end
file:close()
local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
dofile(directory .. "/titlebar-library.lua")
hl.plugin.load(titlebars_plugin)
local hyprbars = hl.plugin and hl.plugin.hyprbars
if not hyprbars or type(hyprbars.add_button) ~= "function" then return end

local add_button = hyprbars.add_button
-- Omarchy's buttons of this reload, by shape.
local received = {}

hyprbars.add_button = function(button)
  local shape = button and button.shape
  -- A button this file does not know (a newer Omarchy) goes as it came.
  local known = false
  for _, mac_button in ipairs(mac_buttons) do
    if mac_button.shape == shape then known = true end
  end
  if shape == "tile" then return end
  if not known then return add_button(button) end
  received[shape] = button
  for _, mac_button in ipairs(mac_buttons) do
    if not received[mac_button.shape] then return end
  end
  -- Omarchy has just set the bar up (right-aligned, square buttons): the
  -- buttons go to the left, round and with their symbol only on hover.
  hl.config({
    plugin = {
      hyprbars = {
        bar_buttons_alignment = "left",
        button_rounding = button_size // 2,
        icon_on_hover = true,
        bar_text_align = "left",
        bar_title_enabled = true,
      },
    },
  })
  for _, mac_button in ipairs(mac_buttons) do
    local original = received[mac_button.shape]
    local face = {
      bg_color = mac_button.color,
      fg_color = mac_button.symbol_color,
      size = button_size,
      icon = original.icon,
      shape = original.shape,
      action = original.action,
    }
    -- Without a shape the plugin shows the icon as text.
    if mac_button.symbol then
      face.icon = mac_button.symbol
      face.shape = nil
    end
    add_button(face)
  end
  received = {}
end
