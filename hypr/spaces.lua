-- gmodarelli.spaces: macOS-style desktops for Omarchy (Hyprland Lua config).
-- Load it from ~/.config/hypr/bindings.lua, after Omarchy's own bindings:
--
--   dofile(os.getenv("HOME") .. "/.config/omarchy/plugins/gmodarelli.spaces/hypr/spaces.lua")
--
-- The drawing happens in the plugin (Spaces.qml), inside omarchy-shell; these
-- files pick the destination, change desktop and bind the keys and gestures.
local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
-- Mission Control, Alt + Tab and the desktops bar (also loads desktops.lua).
dofile(directory .. "/overview.lua")
-- The desktop switch that slides like on a Mac (shortcuts and 3-finger swipe).
dofile(directory .. "/slide.lua")
