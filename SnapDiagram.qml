import QtQuick
import qs.Commons as Commons
import "lib/snap-layouts.mjs" as Layouts

// Tanto un arrastre sin captura del puntero como un clic usan los mismos
// rectángulos. Los pequeños espacios entre zonas también son seleccionables.
Item {
  id: diagram
  required property var zones
  property int selected: -1
  property bool numbered: false
  property real gutter: 3
  property string label: ""
  signal hovered(int index)
  signal chosen(int index)

  function zoneAt(x, y) {
    const localX = Layouts.units * x / width
    const localY = Layouts.units * y / height
    return zones.findIndex(tile => localX >= tile.x && localY >= tile.y
      && localX < tile.x + tile.width && localY < tile.y + tile.height)
  }

  Repeater {
    model: diagram.zones
    delegate: Rectangle {
      id: tile
      required property var modelData
      required property int index
      readonly property bool marked: index === diagram.selected
      x: Math.round(diagram.width * modelData.x / Layouts.units) + diagram.gutter / 2
      y: Math.round(diagram.height * modelData.y / Layouts.units) + diagram.gutter / 2
      width: Math.max(1, Math.round(diagram.width * modelData.width / Layouts.units) - diagram.gutter)
      height: Math.max(1, Math.round(diagram.height * modelData.height / Layouts.units) - diagram.gutter)
      radius: Math.min(diagram.numbered ? 7 : 4, width / 4, height / 4)
      color: marked ? Commons.Color.accent : Qt.alpha(Commons.Color.foreground, 0.16)
      border.width: 1
      border.color: marked ? Commons.Color.accent : Qt.alpha(Commons.Color.foreground, 0.3)
      Accessible.role: Accessible.Button
      Accessible.name: diagram.label + " " + (index + 1)
      Accessible.onPressAction: diagram.chosen(index)
      Text {
        visible: diagram.numbered
        anchors.centerIn: parent
        text: String(tile.index + 1)
        font.pixelSize: 18
        font.weight: Font.DemiBold
        textFormat: Text.PlainText
        color: tile.marked ? Commons.Color.background : Commons.Color.foreground
      }
    }
  }

  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    hoverEnabled: true
    onPositionChanged: mouse => {
      const index = diagram.zoneAt(mouse.x, mouse.y)
      if (index >= 0) diagram.hovered(index)
    }
    onClicked: mouse => {
      const index = diagram.zoneAt(mouse.x, mouse.y)
      if (index >= 0) diagram.chosen(index)
    }
  }
}
