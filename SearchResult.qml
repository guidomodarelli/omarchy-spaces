import QtQuick
import Quickshell
import qs.Commons as Commons

Rectangle {
  id: row
  required property var result
  required property string hint
  required property string glyph
  required property bool selected
  signal pointed()
  signal triggered()
  radius: Commons.Style.space(8)
  color: selected ? Commons.Style.selectedFill : "transparent"
  Accessible.role: Accessible.ListItem
  Accessible.name: result.name
  Accessible.description: hint
  Accessible.selected: selected
  Accessible.onPressAction: triggered()

  Image {
    id: icon
    anchors { left: parent.left; leftMargin: Commons.Style.space(11); verticalCenter: parent.verticalCenter }
    width: Commons.Style.space(27)
    height: width
    source: {
      const name = row.result.entry?.icon ?? ""
      if (name.startsWith("/")) return Commons.Util.fileUrl(name)
      return name ? Quickshell.iconPath(name, true) : ""
    }
    sourceSize: Qt.size(width * 2, height * 2)
  }
  Text {
    anchors.centerIn: icon
    visible: icon.status !== Image.Ready
    textFormat: Text.PlainText
    text: row.glyph
    color: Commons.Color.accent
    font.family: Commons.Style.font.family
    font.pixelSize: Commons.Style.space(21)
  }
  Text {
    anchors { left: icon.right; right: detail.left; margins: Commons.Style.space(14); verticalCenter: parent.verticalCenter }
    color: Commons.Color.popups.text
    textFormat: Text.PlainText
    text: row.result.name
    elide: Text.ElideMiddle
    font.family: "sans-serif"
    font.pixelSize: Commons.Style.space(16)
    font.weight: row.selected ? Font.DemiBold : Font.Normal
  }
  Text {
    id: detail
    anchors { right: parent.right; rightMargin: Commons.Style.space(14); verticalCenter: parent.verticalCenter }
    width: Math.min(implicitWidth, row.width * 0.36)
    textFormat: Text.PlainText
    text: row.hint
    elide: Text.ElideLeft
    font.family: "sans-serif"
    font.pixelSize: Commons.Style.space(13)
    color: Commons.Color.popups.text
    opacity: 0.86
  }
  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onPositionChanged: row.pointed()
    onClicked: row.triggered()
  }
}
