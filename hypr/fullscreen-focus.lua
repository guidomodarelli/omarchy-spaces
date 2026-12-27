-- En Hyprland, subir la ventana activa no retira el permiso de las
-- flotantes para cubrirla. Bajarlas de adelante hacia atrás conserva su
-- orden relativo y permite volver a seleccionarlas sin salir del video.
hl.on("window.active", function(active)
  if not active or not active.workspace then return end
  if active.fullscreen ~= 2 then
    -- Recuperar el permiso de dibujarse sobre el video no basta para
    -- recibir clics. La flotante también debe subir en la pila de entrada.
    local fullscreen = active.workspace.fullscreen_window
    if fullscreen and fullscreen.fullscreen == 2 and active.floating and not active.pinned then
      hl.dispatch(hl.dsp.window.alter_zorder({ window = active, mode = "top" }))
    end
    return
  end
  local windows = active.workspace:get_windows()
  for index = #windows, 1, -1 do
    local window = windows[index]
    if window.mapped and not window.hidden and window.floating and not window.pinned
        and window.fullscreen == 0 then
      hl.dispatch(hl.dsp.window.alter_zorder({ window = window, mode = "bottom" }))
    end
  end
end)
