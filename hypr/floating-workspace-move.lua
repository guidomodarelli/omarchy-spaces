local layouts = require("default.hypr.paths").state_home .. "/omarchy/workspace-layouts/"
local floated_tag = "omarchy-mode-floated"

-- Like omarchy-hyprland-workspace-layout-current, consult the saved mode:
-- Hyprland's tiledLayout still says dwindle on a floating desktop.
local function saved_mode(name, field)
  local file = io.open(layouts .. name .. ".lua", "r")
  if not file then return nil end
  local contents = file:read("*a")
  file:close()
  return contents:match(field .. '%s*=%s*"(%a+)"')
end

hl.on("window.move_to_workspace", function(window, workspace)
  local destination = workspace and tonumber(workspace.id)
  if not destination or destination < 1 or not window.floating or window.pinned
      or not o.has_tag(window, floated_tag) then return end

  local mode = saved_mode(destination, "mode") or saved_mode("default", "default")
  if mode == "floating" then return end

  -- Before Omarchy's deferred arrange, release only this window from the
  -- source layout. It now floats independently, like a manual Super + T.
  hl.dispatch(hl.dsp.window.tag({ window = window, tag = "-" .. floated_tag }))
end)
