import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Ui

// Inicio y Buscar deben soltar el teclado en las mismas condiciones,
// incluso si uno reemplaza al otro durante la animación de apertura.
KeyboardPanel {
  id: panel
  required property var strings
  property var spaces: null
  property int pendingWorkspace: 0
  readonly property bool superseded: !!bar?.sessionLocked || !!spaces?.overlayActive
  onSupersededChanged: if (open && superseded) close()
  // Al reabrir durante el fundido, Wayland puede avisar de la pérdida de
  // foco del cierre anterior antes de entregar el teclado de nuevo. Solo
  // aceptar una pérdida si esta apertura recibió foco o ya terminó el
  // enfoque inicial de KeyboardPanel. El tiempo por sí solo no cierra nada.
  property bool receivedFocus: false
  onOpenChanged: receivedFocus = false
  property Connections focusListener: Connections {
    target: panel.focusTarget ? panel.focusTarget.Window.window : null
    function onActiveChanged() {
      if (!panel.open) return
      if (target.active) panel.receivedFocus = true
      else if (panel.receivedFocus || panel.focusPrimed) panel.close()
    }
  }

  function prepare() {
    if (bar?.sessionLocked) return false
    if (!open) pendingWorkspace = spaces?.prepareStartMenu() ?? 0
    return true
  }

  readonly property string scripts: Quickshell.env("HOME") + "/.config/omarchy/plugins/gmodarelli.spaces/extras/desktop/"
  readonly property var commands: ({
    network: "omarchy-shell shell summon omarchy.network", audio: "omarchy-shell shell summon omarchy.audio",
    bluetooth: "omarchy-shell shell summon omarchy.bluetooth",
    files: "omarchy-launch-files", settings: "omarchy-menu toggle setup",
    appearance: "omarchy-menu toggle appearance", advanced: "omarchy-menu toggle root",
    lock: "omarchy-system-lock", suspend: "systemctl suspend", monitor: "omarchy-launch-tui btop",
    logout: "omarchy-system logout", reboot: "omarchy-system reboot", shutdown: "omarchy-system shutdown",
    capture: "omarchy-menu toggle trigger.capture", clipboard: "omarchy-shell shell summon omarchy.clipboard",
    documents: 'xdg-open "$(xdg-user-dir DOCUMENTS)"', downloads: 'xdg-open "$(xdg-user-dir DOWNLOAD)"',
    pictures: 'xdg-open "$(xdg-user-dir PICTURES)"', keys: "omarchy-menu-keybindings"
  })
  function label(key) { return strings.t("start." + key) }
  // La confirmación de un desplazamiento anterior puede llegar cuando Inicio
  // ya está abierto en el destino. Solo el siguiente cambio debe cerrarlo.
  function workspaceChanged(id) {
    if (open && id !== pendingWorkspace) close()
    pendingWorkspace = 0
  }
  readonly property var icons: ({
    network:"", audio:"", bluetooth:"", files:"", documents:"󰈙", downloads:"", pictures:"", options:"", session:"",
    overview:"󰖲", snap:"󰕰", desktop:"󰍹", lock:"", monitor:"󰄪", suspend:"", logout:"󰍃",
    reboot:"", shutdown:"", cancel:"", settings:"", appearance:"", capture:"",
    clipboard:"", keys:"", profile:"", advanced:"", start:""
  })
  function runAction(key) {
    close()
    if (key === "profile") Quickshell.execDetached(["python3", scripts + "switch_profile.py"])
    else if (key === "overview") Hyprland.dispatch('hl.dsp.event("omarchy-spaces-switcher mission-control")')
    else if (key === "snap") Hyprland.dispatch("function() omarchy_spaces_picker() end")
    else if (key === "desktop") Hyprland.dispatch("function() omarchy_spaces_show_desktop() end")
    else if (commands[key]) bar.run(commands[key])
  }
  function launch(entry) {
    if (!entry) return
    close()
    Quickshell.execDetached(["gtk-launch", entry.id])
  }
}
