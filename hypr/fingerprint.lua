-- Solo donde extras/fingerprint/install.sh dejó activo el aviso de huella.
local config = os.getenv("XDG_CONFIG_HOME")
if not config or config == "" then config = os.getenv("HOME") .. "/.config" end
local installed = io.open(config .. "/sudo-fingerprint/monitor.py", "r")
if not installed then return end
installed:close()

-- Respetar la preferencia global de desenfoque, incluso con renderizado por CPU.
hl.layer_rule({
  match = { namespace = "^sudo-fingerprint$" },
  blur = true,
  animation = "fade",
})

-- En muchas laptops (como las Samsung Galaxy Book) el lector de huella está en
-- el botón de encendido. Con la pantalla bloqueada y apagada, el bloqueo de
-- Omarchy deja de escuchar el lector hasta que llega una tecla o el mouse a la
-- pantalla de bloqueo, y el botón de encendido no llega: lo atrapa el atajo del
-- menú de energía. Con la sesión bloqueada, el botón despierta el bloqueo, que
-- vuelve a escuchar el lector; sin bloqueo, abre el menú de energía como siempre.
o.rebind(
  "XF86PowerOff",
  "Menú de energía (bloqueado: reactiva la huella)",
  'if [ "$(omarchy-shell lock isLocked 2>/dev/null)" = true ]; then omarchy-shell lock wake; else omarchy-menu toggle system; fi',
  { locked = true }
)
