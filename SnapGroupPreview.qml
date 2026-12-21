import QtQuick
import Quickshell.Widgets
import qs.Commons as Commons

// Una vista de escritorio dentro de la misma grilla que las ventanas. Cada
// miembro conserva su zona, incluso si quedaron huecos en la distribución.
Item {
  id: preview
  required property var group
  required property string title
  required property Component background
  required property bool selected
  required property real labelHeight
  required property int duration
  signal pressed()
  signal chosen()
  readonly property var box: [Math.round(x), Math.round(y), Math.round(width), Math.round(height)]
  Accessible.role: Accessible.Button
  Accessible.name: title
  Accessible.selected: selected
  Accessible.onPressAction: chosen()

  Behavior on x { enabled: preview.duration > 0; NumberAnimation { duration: preview.duration; easing.type: Easing.OutCubic } }
  Behavior on y { enabled: preview.duration > 0; NumberAnimation { duration: preview.duration; easing.type: Easing.OutCubic } }
  Behavior on width { enabled: preview.duration > 0; NumberAnimation { duration: preview.duration; easing.type: Easing.OutCubic } }
  Behavior on height { enabled: preview.duration > 0; NumberAnimation { duration: preview.duration; easing.type: Easing.OutCubic } }

  ClippingRectangle {
    id: desktop
    anchors.fill: parent
    color: Commons.Color.background
    radius: 6
    Loader { anchors.fill: parent; sourceComponent: preview.background }
    Item {
      id: layout
      anchors { fill: parent; margins: Math.min(10, preview.width * 0.02) }
      Repeater {
        model: preview.group?.members.length ?? 0
        delegate: ClippingRectangle {
          id: member
          required property int index
          readonly property var entry: preview.group?.members[index]
          readonly property var tile: entry ? preview.group.panes[entry.index] : null
          readonly property var area: preview.group?.area
          readonly property real gap: Math.min(4, layout.width * 0.01)
          visible: !!tile
          x: tile ? Math.round(layout.width * (tile.x - area.x) / area.width + gap) : 0
          y: tile ? Math.round(layout.height * (tile.y - area.y) / area.height + gap) : 0
          width: tile ? Math.max(1, Math.round(layout.width * tile.width / area.width - 2 * gap)) : 1
          height: tile ? Math.max(1, Math.round(layout.height * tile.height / area.height - 2 * gap)) : 1
          radius: 4
          color: Qt.alpha(Commons.Color.background, 0.9)
          WindowCapture {
            id: capture
            anchors.fill: parent
            windowHandle: member.entry?.window?.wayland ?? null
            constraintSize: Qt.size(Math.max(1, member.width * 2), Math.max(1, member.height * 2))
          }
          Text {
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 6 }
            visible: !capture.hasContent
            text: member.entry?.window?.title ?? ""
            textFormat: Text.PlainText
            color: Commons.Color.foreground
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
          }
        }
      }
    }
  }
  Rectangle {
    anchors.fill: parent
    radius: desktop.radius
    color: "transparent"
    border.width: preview.selected ? 3 : 2
    border.color: preview.selected ? "#a3c8ed" : (pointer.containsMouse ? "#c9d3de" : "#7d8b9c")
  }
  Text {
    anchors { top: desktop.bottom; topMargin: 6; left: parent.left; right: parent.right }
    height: preview.labelHeight - 6
    horizontalAlignment: Text.AlignHCenter
    text: preview.title
    color: preview.selected ? "#f3f6fa" : "#aab6c3"
    font.pixelSize: 14
    font.weight: preview.selected ? Font.DemiBold : Font.Normal
    textFormat: Text.PlainText
    elide: Text.ElideRight
  }
  MouseArea {
    id: pointer
    anchors.fill: parent
    anchors.bottomMargin: -preview.labelHeight
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    // Interrumpir la salida al pulsar, confirmar solo al soltar dentro.
    onPressed: preview.pressed()
    onClicked: preview.chosen()
  }
}
