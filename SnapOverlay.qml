import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons as Commons
import "lib/snap-layouts.mjs" as Layouts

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
  // Pedir el desenfoque al compositor solo en el hueco por completar. El
  // resto del escritorio conserva la nitidez y no hay que capturarlo.
  BackgroundEffect.blurRegion: Region { item: assist.active ? assist : null }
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
      visible: panel.session.interactive && !assist.active
    }
    Rectangle {
      id: preview
      readonly property var box: panel.session.preview
      visible: !!box && !assist.active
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
      readonly property var area: panel.session.area
      readonly property var zone: panel.session.layout?.zones[panel.session.zoneIndex]
      active: panel.session.mode === "assist" && !!zone && !!area
      // El fondo llega a los límites de la zona, incluidos los márgenes
      // que Hyprland deja entre ventanas.
      readonly property var bounds: active ? Layouts.zoneBounds(area, zone) : null
      x: bounds?.x ?? 0
      y: bounds?.y ?? 0
      width: bounds?.width ?? 0
      height: bounds?.height ?? 0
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
