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
