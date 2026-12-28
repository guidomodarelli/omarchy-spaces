-- gmodarelli.spaces: macOS-style desktops for Omarchy (Hyprland Lua config).
-- Load it from ~/.config/hypr/bindings.lua, after Omarchy's own bindings:
--
--   dofile(os.getenv("HOME") .. "/.config/omarchy/plugins/gmodarelli.spaces/hypr/spaces.lua")
--
-- The drawing happens in the plugin (Spaces.qml), inside omarchy-shell; these
-- files pick the destination, change desktop and bind the keys and gestures.
local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$")
-- Super and Alt releases, shared by the two ways of switching windows.
local modifier_release = dofile(directory .. "/modifier-release.lua")
-- Mission Control, Super + Tab and the desktops bar (also loads desktops.lua).
loadfile(directory .. "/overview.lua")(modifier_release)
-- Alt + Tab like on Windows: windows in order of use, with no animation.
loadfile(directory .. "/window-cycle.lua")(modifier_release)
-- The desktop switch that slides like on a Mac (shortcuts and 3-finger swipe).
dofile(directory .. "/slide.lua")
-- Titlebars of floating windows like on a Mac (red, yellow and green buttons).
local family, has_widget = dofile(directory .. "/family.lua")
dofile(directory .. "/titlebars.lua")
local options = assert(loadfile(directory .. "/window-options.lua"))(omarchy_spaces_options)
assert(loadfile(directory .. "/focus-highlight.lua"))(options)
assert(loadfile(directory .. "/mouse-focus.lua"))(options)
assert(loadfile(directory .. "/glass.lua"))(omarchy_spaces_options and omarchy_spaces_options.glass)
assert(loadfile(directory .. "/workspace-policy.lua"))(options.floating_only)
assert(loadfile(directory .. "/desktop-actions.lua"))(family, options.floating_only, has_widget)
dofile(directory .. "/flameshot.lua")
dofile(directory .. "/agent-console.lua")
dofile(directory .. "/disable-zoom.lua")
dofile(directory .. "/folio.lua")
dofile(directory .. "/fingerprint.lua")
-- Geometría de ventanas flotantes y traslado a escritorios en mosaico.
dofile(directory .. "/floating-full-width.lua")
dofile(directory .. "/fullscreen-focus.lua")
loadfile(directory .. "/snap-session.lua")(modifier_release)
dofile(directory .. "/window-center.lua")
if not options.floating_only then dofile(directory .. "/floating-workspace-move.lua") end
if family then dofile(directory .. "/hover-picker.lua") end
