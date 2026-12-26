import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Ui
import qs.Commons as Commons

Grid {
  id: root
  required property var bar
  property Item popoutOwner: root
  property bool showSearch: true
  readonly property bool family: Object.values(bar?.layoutConfig ?? {}).some(group =>
    Array.isArray(group) && group.some(item => item.id === "gmodarelli.spaces" && item.spacesFamily === true))
  readonly property var monitor: QsWindow.window?.screen ? Hyprland.monitorFor(QsWindow.window.screen) : null
  columns: bar?.vertical ? 1 : 2
  spacing: Commons.Style.space(1)
  Commons.Translations { id: labels; directory: Qt.resolvedUrl("i18n") }

  function close() { searchPanel.open = false }
  SearchPanel {
    id: searchPanel
    owner: root.popoutOwner
    // KeyboardPanel usa el centro del ancla como origen de la animación.
    // Tomar la barra completa mantiene ese eje aunque la lupa esté a la derecha.
    anchorItem: root.QsWindow.window?.contentItem ?? searchButton
    bar: root.bar
    strings: labels
    spaces: root.bar?.shell?.serviceFor("gmodarelli.spaces") ?? null
  }
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!root.showSearch || !root.monitor?.focused) return
      if (event.name === "custom" && event.data === "spaces-menu search") searchPanel.toggle()
      if (event.name === "workspacev2" && searchPanel.open)
        searchPanel.workspaceChanged(Number(String(event.data).split(",", 1)[0]))
    }
  }
  WidgetButton {
    id: searchButton
    bar: root.bar
    text: ""
    visible: root.showSearch
    tooltipText: labels.t("search.title") + (root.family ? "  ·  " + labels.t("search.shortcut") : "")
    Accessible.name: labels.t("search.title")
    onPressed: searchPanel.toggle()
  }
  WidgetButton {
    bar: root.bar
    text: "󰖲"
    tooltipText: labels.t("start.overview") + "  ·  Super+Tab"
    Accessible.name: labels.t("start.overview")
    onPressed: searchPanel.runAction("overview")
  }
}
