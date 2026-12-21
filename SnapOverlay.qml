import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons as Commons

PanelWindow {
  id: panel
  required property var session
  visible: session.active
  screen: session.targetScreen
  anchors { top: true; bottom: true; left: true; right: true }
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.namespace: "omarchy-spaces-snap"
  WlrLayershell.keyboardFocus: session.interactive ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
  // La capa de arrastre nunca intercepta el botón que tiene que soltar Hyprland.
  mask: Region {
    item: panel.session.mode === "picker" && panel.session.observingClicks
      ? selector : panel.session.interactive ? canvas : null
  }

  function releasedOutside(x, y) { canvas.releasedOutside(x, y) }

  function nearPicker(x, y) {
    const margin = 20
    return x >= selector.x - margin && x <= selector.x + selector.width + margin && y <= selector.y + selector.height + margin
  }
  function hit(x, y) { return selector.hit(x - selector.x, y - selector.y) }

  SnapInput {
    id: canvas
    anchors.fill: parent
    mode: panel.session.mode
    picker: selector
    onDismissed: panel.session.cancel()
    onNavigate: event => {
      if (panel.session.mode === "picker") event.accepted = selector.navigate(event.key)
      else if (panel.session.mode === "assist" && assist.item) event.accepted = assist.item.navigate(event.key)
    }
    Rectangle {
      anchors.fill: parent
      color: Qt.alpha(Commons.Color.background, panel.session.mode === "edit" ? 0.68 : 0.16)
      visible: panel.session.interactive
    }
    Rectangle {
      id: preview
      readonly property var box: panel.session.preview
      visible: !!box
      x: box?.x ?? 0
      y: box?.y ?? 0
      width: box?.width ?? 0
      height: box?.height ?? 0
      radius: Math.max(8, Commons.Style.cornerRadius)
      border.width: 3
      border.color: Commons.Color.accent
      color: Qt.alpha(Commons.Color.accent, 0.22)
    }

    Loader {
      id: assist
      active: panel.session.mode === "assist"
      anchors.fill: preview
      sourceComponent: SnapAssist { session: panel.session }
    }
    SnapPicker {
      id: selector
      session: panel.session
      visible: session.showingPicker
      x: Math.round(((session.targetScreen?.width ?? 0) - width) / 2)
      y: (session.area?.y ?? 0) + 10
    }
    Loader {
      id: editor
      anchors.centerIn: parent
      active: panel.session.mode === "edit"
      focus: active
      sourceComponent: SnapEditor { session: panel.session }
    }
  }
}
