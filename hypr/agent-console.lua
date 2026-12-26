-- La consola vacía de Omarchy inicia el agente predeterminado al crearse.
-- Abrirla con la ventana elegida evita iniciar dos agentes. Aplicar la regla
-- después del menú para que no expire mientras el usuario decide.
local choose_agent = [[
  exec 9>"$XDG_RUNTIME_DIR/spaces-agent-console.lock"
  flock -n 9 || exit 0
  choice=$(omarchy-menu-select "Elegí un agente" Codex Claude) || {
    [ "$?" -eq 1 ] && exit 0
    notify-send "Consola" "No se pudo abrir el menú de Omarchy."
    exit 1
  }
  case "$choice" in
    Codex) agent=codex ;;
    Claude) agent=claude ;;
    *) exit 0 ;;
  esac
  hyprctl dispatch "hl.dsp.exec_cmd(\"omarchy-agent --agent $agent\", { workspace = \"special:qconsole\" })"
]]

o.rebind("SUPER + code:49", "Mostrar u ocultar la consola de agentes", function()
  local console = hl.get_workspace("special:qconsole")
  if console and (console.visible or not console.is_empty) then
    hl.dispatch(hl.dsp.workspace.toggle_special("qconsole"))
  else
    hl.exec_cmd(choose_agent)
  end
end)
