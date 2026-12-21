import QtQuick
import qs.Commons as Commons
import "lib/snap-layouts.mjs" as Layouts

Rectangle {
  id: picker
  required property var session
  readonly property bool passive: session.mode === "drag"
  readonly property int columns: Math.min(Layouts.presets.length, Math.max(2, Math.floor((width - 18) / 104)))
  readonly property real cellWidth: (width - 24) / columns
  readonly property real cellHeight: Math.min(98, Math.round(cellWidth * 0.60) + 19)
  // Un delegado entrega una copia del objeto al cruzar el límite QML/JS.
  readonly property int chosenLayout: !session.choice ? -1 : session.available.findIndex(design =>
    design.id ? design.id === session.choice.layout.id : design.name === session.choice.layout.name)
  readonly property int savedIndex: chosenLayout - Layouts.presets.length
  readonly property bool editable: savedIndex >= 0
  readonly property string issue: session.storage.ready ? "" : session.storage.issue
  width: Math.min(814, Math.max(200, (session.targetScreen?.width ?? 1024) - 32))
  height: grid.y + grid.height + 10 + (issue ? 34 : 0)
  radius: 15
  color: Qt.alpha(Commons.Color.background, 0.97)
  border.width: 1
  border.color: Qt.alpha(Commons.Color.foreground, 0.25)

  function hit(x, y) {
    if (x < grid.x || y < grid.y || x >= grid.x + grid.width || y >= grid.y + grid.height) return null
    const column = Math.floor((x - grid.x) / cellWidth)
    const row = Math.floor((y - grid.y) / cellHeight)
    const cell = entries.itemAt(row * columns + column)
    if (!cell) return null
    const diagram = cell.diagram
    const point = diagram.mapFromItem(picker, x, y)
    const index = diagram.zoneAt(point.x, point.y)
    return index < 0 ? null : { layout: cell.modelData, index }
  }

  function navigate(key) {
    const layouts = session.available
    if (key === Qt.Key_N && create.enabled) {
      session.showEditor(-1)
      return true
    }
    if (key === Qt.Key_E && editable) {
      session.showEditor(savedIndex)
      return true
    }
    if (key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Space) {
      if (session.choice) session.place(session.choice.layout, session.choice.index, session.address)
      else session.choice = { layout: layouts[0], index: 0 }
      return true
    }
    const back = key === Qt.Key_Left || key === Qt.Key_Up || key === Qt.Key_Backtab
    if (!back && key !== Qt.Key_Right && key !== Qt.Key_Down && key !== Qt.Key_Tab) return false
    let index = chosenLayout
    let zone = (session.choice?.index ?? -1) + (back ? -1 : 1)
    if (index < 0 || key === Qt.Key_Backtab || key === Qt.Key_Tab || zone < 0 || zone >= layouts[index].zones.length) {
      index = index < 0 ? (back ? layouts.length - 1 : 0) : (index + (back ? -1 : 1) + layouts.length) % layouts.length
      zone = back ? layouts[index].zones.length - 1 : 0
    }
    session.choice = { layout: layouts[index], index: zone }
    return true
  }

  MouseArea { anchors.fill: parent }
  Text {
    x: 19
    y: 12
    height: 32
    width: Math.max(0, actions.x - x - 8)
    text: picker.session.translate(picker.passive ? "snap.drop" : "snap.pick")
    color: Commons.Color.foreground
    font.pixelSize: 16
    font.weight: Font.DemiBold
    elide: Text.ElideRight
    verticalAlignment: Text.AlignVCenter
    textFormat: Text.PlainText
  }
  Row {
    id: actions
    anchors.right: parent.right
    anchors.rightMargin: 15
    y: 12
    spacing: 7
    visible: !picker.passive
    SnapButton {
      visible: picker.editable
      text: picker.session.translate("snap.edit")
      onClicked: picker.session.showEditor(picker.savedIndex)
    }
    SnapButton {
      id: create
      enabled: picker.session.storage.ready && picker.session.storage.saved.length < Layouts.maxSavedLayouts
      text: picker.session.translate("snap.new")
      onClicked: picker.session.showEditor(-1)
    }
  }
  Grid {
    id: grid
    x: 12
    y: 52
    columns: picker.columns
    width: parent.width - 24
    height: Math.ceil(picker.session.available.length / columns) * picker.cellHeight
    Repeater {
      id: entries
      model: picker.session.available
      delegate: Item {
        id: cell
        required property var modelData
        required property int index
        property alias diagram: miniature
        width: picker.cellWidth
        height: picker.cellHeight
        SnapDiagram {
          id: miniature
          x: 6
          y: 2
          width: parent.width - 12
          height: parent.height - 29
          zones: cell.modelData.zones
          label: caption.text
          selected: picker.chosenLayout === cell.index ? picker.session.choice.index : -1
          onHovered: index => picker.session.choice = { layout: cell.modelData, index }
          onChosen: index => picker.session.place(cell.modelData, index, picker.session.address)
        }
        Text {
          id: caption
          anchors { top: miniature.bottom; topMargin: 3; left: miniature.left; right: miniature.right }
          horizontalAlignment: Text.AlignHCenter
          text: picker.session.title(cell.modelData)
          color: miniature.selected >= 0 ? Commons.Color.accent : Commons.Color.foreground
          opacity: miniature.selected >= 0 ? 1 : 0.8
          font.pixelSize: 12
          elide: Text.ElideRight
          textFormat: Text.PlainText
        }
        MouseArea {
          visible: cell.index >= Layouts.presets.length
          anchors.fill: caption
          cursorShape: Qt.PointingHandCursor
          onClicked: picker.session.showEditor(cell.index - Layouts.presets.length)
        }
      }
    }
  }
  Text {
    visible: !!picker.issue
    x: 20
    y: grid.y + grid.height
    color: Commons.Color.urgent
    text: picker.issue ? picker.session.translate(picker.issue) : ""
    width: retry.x - x - 4
    font.pixelSize: 13
    elide: Text.ElideRight
    textFormat: Text.PlainText
  }
  SnapButton {
    id: retry
    visible: !!picker.issue
    x: parent.width - width - 15
    y: grid.y + grid.height
    text: picker.session.translate("snap.retry")
    onClicked: picker.session.storage.retry()
  }
}
