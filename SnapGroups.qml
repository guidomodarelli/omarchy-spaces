import QtQuick
import qs.Commons as Commons
import "lib/snap-layouts.mjs" as Layouts

// Vista adicional en Super + Tab. No altera la lista ni el orden de las
// ventanas individuales que se recorren con Tab.
Item {
  id: strip
  required property var session
  required property var groups
  signal pressed()
  signal chosen(var group)
  readonly property real thumbnailWidth: Math.min(172, Math.max(114, width / 6 - 14))
  visible: groups.length > 0
  height: visible ? Math.round(thumbnailWidth * 0.54) + 38 : 0

  Text {
    id: label
    anchors { left: parent.left; verticalCenter: row.verticalCenter; verticalCenterOffset: -10 }
    font.pixelSize: 14
    font.weight: Font.DemiBold
    text: strip.session?.translate("snap.groups") ?? ""
    color: "#f3f6fa"
    textFormat: Text.PlainText
  }
  ListView {
    id: row
    anchors { top: parent.top; bottom: parent.bottom; left: label.right; leftMargin: 18; right: parent.right }
    clip: true
    orientation: ListView.Horizontal
    spacing: 16
    model: strip.groups
    boundsBehavior: Flickable.StopAtBounds
    delegate: Item {
      id: group
      required property var modelData
      required property int index
      width: strip.thumbnailWidth
      height: row.height
      Accessible.role: Accessible.Button
      Accessible.name: caption.text
      Accessible.onPressAction: strip.chosen(modelData)
      Rectangle {
        id: miniature
        width: group.width
        height: Math.round(group.width * 0.54)
        radius: 8
        color: Qt.alpha(Commons.Color.background, 0.75)
        border.width: pointer.containsMouse ? 2 : 1
        border.color: pointer.containsMouse ? Commons.Color.accent : "#75ffffff"
        Repeater {
          model: group.modelData.members
          delegate: Rectangle {
            id: member
            required property var modelData
            readonly property var tile: group.modelData.layout.zones[modelData.index]
            x: 5 + (miniature.width - 8) * tile.x / Layouts.units
            y: 5 + (miniature.height - 8) * tile.y / Layouts.units
            width: (miniature.width - 8) * tile.width / Layouts.units - 2
            height: (miniature.height - 8) * tile.height / Layouts.units - 2
            color: Qt.alpha(Commons.Color.accent, 0.24)
            radius: 3
            WindowCapture {
              anchors.fill: parent
              windowHandle: member.modelData.window?.wayland ?? null
              constraintSize: Qt.size(Math.ceil(width * 2), Math.ceil(height * 2))
            }
          }
        }
      }
      Text {
        id: caption
        anchors { top: miniature.bottom; topMargin: 4; left: parent.left; right: parent.right }
        text: (group.index < 9 ? String(group.index + 1) + "  ·  " : "") + strip.session.title(group.modelData.layout)
        color: "#f3f6fa"
        textFormat: Text.PlainText
        font.pixelSize: 13
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
      }
      MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        // El cierre puede terminar antes de soltar el botón. Interrumpirlo
        // al pulsar, pero confirmar el grupo solo con el clic completo.
        onPressed: strip.pressed()
        onClicked: strip.chosen(group.modelData)
      }
    }
  }
}
