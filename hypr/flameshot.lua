for _, keys in ipairs({ "SUPER + ALT + X", "SUPER + SHIFT + X" }) do
  o.rebind(keys, "Capturar una región con Flameshot", "flameshot gui")
end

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

-- Corregir un conflicto de foco únicamente durante el mapeo. Una selección
-- posterior del usuario siempre prevalece, incluso en el mismo escritorio.
hl.on("window.open", function(window)
  if window.class ~= "flameshot" or window.title ~= "flameshot" or window.fullscreen == 2 then return end
  local active = hl.get_active_workspace()
  if window.hidden or not active or not window.workspace or window.workspace.id ~= active.id then return end
  hl.dispatch(hl.dsp.focus({ window = window }))
  hl.dispatch(hl.dsp.window.fullscreen({ window = window, mode = "fullscreen", action = "set" }))
end)
