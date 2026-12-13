-- Notices when Super or Alt is released, for the shortcuts that act while the
-- modifier is held: the window switcher (overview.lua) confirms the marked
-- window and the Alt + Tab cycle (window-cycle.lua) ends.
--
-- Releasing the modifier cannot be a plain release shortcut: if it is
-- released while Tab is still held (both keys at once), Hyprland sees an extra
-- key and the shortcut only half matches, so it never fires. Instead, pressing
-- the modifier asks Hyprland to call this same shortcut again when that key is
-- released, regardless of which other keys are still held: the global
-- dispatcher does it, and here it notifies no app because none registered
-- release_shortcut. Each key's second call is its release. o.bind is used and
-- not o.rebind: holding left Alt already has dictation.
--
-- Load it once (spaces.lua) and pass it to the modules that listen: each load
-- binds the four keys again.
local release_shortcut = "omarchy-spaces:modifier-release"
local options = { non_consuming = true, transparent = true, ignore_mods = true, submap_universal = true }
local modifier_keys = {
  { modifier = "SUPER", key = "Super_L", name = "Super" },
  { modifier = "SUPER", key = "Super_R", name = "Super" },
  { modifier = "ALT", key = "Alt_L", name = "Alt" },
  { modifier = "ALT", key = "Alt_R", name = "Alt" },
}
local listeners = {}

for _, modifier_key in ipairs(modifier_keys) do
  local held = false
  o.bind(modifier_key.modifier .. " + " .. modifier_key.key,
    "Finish switching windows when " .. modifier_key.name .. " is released", function()
    if held then
      held = false
      for _, listener in ipairs(listeners) do listener(modifier_key.modifier) end
      return
    end
    held = true
    hl.dispatch(hl.dsp.global(release_shortcut))
  end, options)
end

return {
  --- Calls listener(modifier) each time Super or Alt is released, with
  --- modifier "SUPER" or "ALT".
  on_release = function(listener) table.insert(listeners, listener) end,
}
