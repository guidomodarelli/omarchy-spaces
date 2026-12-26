-- Taskbar restaura las ventanas de special:minimized aunque el dock esté apagado.
local family, floating_only, has_widget = ...
local function minimize(window)
  if not window or not window.mapped or window.hidden or window.pinned or not window.workspace
      or window.workspace.id < 1 then return end
  local origin = tostring(window.workspace.id)
  for _, tag in ipairs(window.tags or {}) do
    if tag:match("^omarchy%-minimized%-from%-%d+$") or tag:match("^spaces%-desktop%-%d+$") then
      hl.dispatch(hl.dsp.window.tag({ window = window, tag = "-" .. tag }))
    end
  end
  hl.dispatch(hl.dsp.window.tag({ window = window, tag = "+omarchy-minimized-from-" .. origin }))
  hl.dispatch(hl.dsp.window.tag({ window = window, tag = "+spaces-desktop-" .. origin }))
  hl.dispatch(hl.dsp.window.move({ window = window, workspace = "special:minimized", follow = false }))
end

-- Las minimizadas no se trasladan con el escritorio al cambiar su número.
function omarchy_spaces_reassign_minimized(previous, current)
  local origin = "omarchy-minimized-from-"
  for _, window in ipairs(hl.get_windows({ tag = origin .. previous })) do
    if window.workspace and window.workspace.name == "special:minimized" then
      for _, prefix in ipairs({ origin, "spaces-desktop-" }) do
        if o.has_tag(window, prefix .. previous) then
          hl.dispatch(hl.dsp.window.tag({ window = window, tag = "-" .. prefix .. previous }))
          hl.dispatch(hl.dsp.window.tag({ window = window, tag = "+" .. prefix .. current }))
        end
      end
    end
  end
end

function omarchy_spaces_show_desktop()
  if omarchy_spaces_finish_slide then omarchy_spaces_finish_slide() end
  local workspace = hl.get_active_workspace()
  if not workspace or workspace.id <= 0 then return end
  local tag = "spaces-desktop-" .. workspace.id
  local restored = false
  for _, window in ipairs(hl.get_windows({ tag = tag })) do
    hl.dispatch(hl.dsp.window.tag({ window = window, tag = "-" .. tag }))
    if window.workspace and window.workspace.name == "special:minimized" and
        o.has_tag(window, "omarchy-minimized-from-" .. workspace.id) then
      hl.dispatch(hl.dsp.window.move({ window = window, workspace = tostring(workspace.id), follow = false }))
      restored = true
    end
  end
  if not restored then
    for _, window in ipairs(workspace:get_windows()) do minimize(window) end
  end
end

local function panel(page)
  return function() hl.dispatch(hl.dsp.event("spaces-menu " .. page)) end
end
-- Evitar que una pulsación de Mayús al buscar oculte la barra en cualquiera de los perfiles.
hl.unbind("SUPER + SHIFT + SPACE")
o.rebind("CTRL + ALT + DELETE", "Opciones de sesión", has_widget and panel("session") or { menu = "system" })
if family or floating_only then o.rebind("SUPER + L", "Bloquear", "omarchy-system-lock") end
o.rebind("SUPER + E", "Abrir Archivos", { omarchy = "files" })
o.rebind("SUPER + D", "Mostrar o restaurar el escritorio", omarchy_spaces_show_desktop)
o.rebind("ALT + F4", "Cerrar ventana", hl.dsp.window.close())
if family then
  o.rebind("SUPER + SPACE", "Buscar", panel("search"))
  o.rebind("SUPER + R", "Abrir Inicio", panel("start"))
end
