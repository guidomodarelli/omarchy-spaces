import QtQuick
import qs.Commons as Commons

Item {
  id: section
  required property string text
  property bool divider: true
  width: parent.width
  height: divider ? 39 : 34
  Rectangle {
    visible: section.divider
    y: 4
    x: 8
    width: parent.width - 16
    height: 1
    color: Commons.Color.popups.text
    opacity: 0.16
  }
  Text {
    anchors { left: parent.left; leftMargin: 10; bottom: parent.bottom; bottomMargin: 5 }
    text: section.text
    color: Commons.Color.popups.text
    font.family: "sans-serif"
    font.pixelSize: 13
    font.weight: Font.DemiBold
    opacity: 0.78
  }
}
