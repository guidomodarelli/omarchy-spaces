import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Ui
import "lib/applications.mjs" as Applications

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

  // No sustituir el modelo debajo del puntero o de la selección del teclado.
  // Si Quickshell todavía está arrancando, esperar al primer catálogo completo.
  property var applications: []
  property Connections initialCatalog: Connections {
    target: DesktopEntries.applications
    enabled: panel.open && !panel.applications.length
    function onValuesChanged() { Qt.callLater(panel.loadInitialCatalog) }
  }
  function loadInitialCatalog() {
    if (open && !applications.length) applications = Applications.snapshot(DesktopEntries.applications.values)
  }

  function prepare() {
    if (bar?.sessionLocked) return false
    if (!open) {
      pendingWorkspace = spaces?.prepareStartMenu() ?? 0
      applications = Applications.snapshot(DesktopEntries.applications.values)
    }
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
  // Una sola apertura por vez. La respuesta de un panel anterior no debe
  // cerrar otro que el usuario ya volvió a abrir.
  property Process launcher: Process {
    property var catalog
    property var entry
    command: ["/usr/bin/python3", panel.scripts + "launch.py"]
    onStarted: {
      write(JSON.stringify(entry) + "\n")
      stdinEnabled = false
    }
    onExited: code => {
      if (code !== 0) console.warn("Spaces DesktopPanel.launch: GIO no abrió la aplicación, código", code)
      if (!panel.open || catalog !== panel.applications) return
      if (code === 0) panel.close()
      else {
        panel.applications = Applications.snapshot(DesktopEntries.applications.values)
        Quickshell.execDetached(["notify-send", "--", panel.label("applications"), panel.label("launchFailed")])
      }
    }
  }
  function launch(entry) {
    if (!open || !entry?.id || launcher.running) return
    launcher.catalog = applications
    launcher.entry = entry
    launcher.stdinEnabled = true
    launcher.running = true
  }
}
