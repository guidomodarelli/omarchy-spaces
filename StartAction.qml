import QtQuick
import qs.Commons as Commons

Rectangle {
  id: action
  required property string text
  property string glyph: ""
  property url iconSource: ""
  property bool submenu: false
  property bool highlighted: false
  property bool highlightOnHover: true
  property bool compact: false
  signal triggered()
  width: parent ? parent.width : implicitWidth
  height: visible ? (compact ? 30 : 36) : 0
  radius: 8
  color: highlighted || (highlightOnHover && pointer.containsMouse) ? Commons.Style.hoverFill : "transparent"
  Accessible.role: Accessible.Button
  Accessible.name: text
  Accessible.onPressAction: triggered()
  Text {
    anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
    width: 20
    horizontalAlignment: Text.AlignHCenter
    font.family: Commons.Style.font.family
    font.pixelSize: 17
    text: action.glyph
    color: Commons.Color.accent
    visible: !action.iconSource.toString()
  }
  Image {
    anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
    width: 20
    height: width
    source: action.iconSource
  }
  Text {
    anchors { left: parent.left; leftMargin: action.glyph || action.iconSource.toString() ? 39 : 10
              right: parent.right; rightMargin: action.submenu ? 24 : 8; verticalCenter: parent.verticalCenter }
    font.family: "sans-serif"
    font.pixelSize: 14
    color: Commons.Color.popups.text
    text: action.text
    textFormat: Text.PlainText
    elide: Text.ElideMiddle
  }
  Text {
    anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
    visible: action.submenu
    text: "›"
    font.pixelSize: 18
    color: Commons.Color.popups.text
  }
  MouseArea {
    id: pointer
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: action.triggered()
  }
}
