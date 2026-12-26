o.rebind("SUPER + ALT + X", "Capturar una región con Flameshot", "flameshot gui")

-- Registrar la flotación en Omarchy evita el tamaño genérico de 1100 px.
o.window("^flameshot$", { float = true })

-- La captura y las preferencias comparten clase. Solo la superficie de
-- selección debe cubrir también el espacio de la barra y del título.
hl.window_rule({
  name = "spaces-flameshot-capture",
  match = { initial_class = "^flameshot$", initial_title = "^flameshot$" },
  fullscreen = true,
  no_anim = true,
  border_size = 0,
  rounding = 0,
  no_shadow = true,
})

-- Si el compositor perdió el foco al mapear la captura, corregirlo una
-- sola vez. No seguir una ventana cerrada ni cambiar de escritorio.
hl.on("window.open", function(window)
  if window.class ~= "flameshot" or window.title ~= "flameshot" then return end
  hl.timer(function()
    local active = hl.get_active_workspace()
    if not window.mapped or window.hidden or not active or not window.workspace
        or window.workspace.id ~= active.id or window.title ~= "flameshot" then return end
    if window.fullscreen ~= 2 then
      hl.dispatch(hl.dsp.focus({ window = window }))
      hl.dispatch(hl.dsp.window.fullscreen({ window = window, mode = "fullscreen", action = "set" }))
    end
  end, { type = "oneshot", timeout = 60 })
end)
