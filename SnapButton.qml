import QtQuick
import QtQuick.Controls.Basic
import qs.Commons as Commons

Button {
  id: button
  property bool primary: false
  property bool destructive: false
  readonly property color tone: destructive ? Commons.Color.urgent : Commons.Color.accent
  implicitWidth: label.implicitWidth + 22
  implicitHeight: 32
  opacity: enabled ? 1 : 0.45
  hoverEnabled: true
  focusPolicy: Qt.TabFocus
  contentItem: Text {
    id: label
    text: button.text
    color: button.primary ? Commons.Color.background : button.destructive ? button.tone : Commons.Color.foreground
    font.pixelSize: 14
    font.weight: Font.Medium
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    textFormat: Text.PlainText
  }
  background: Rectangle {
    radius: 7
    border.width: button.visualFocus ? 2 : 0
    border.color: button.primary ? Commons.Color.foreground : button.tone
    color: button.primary ? button.tone : Qt.alpha(button.tone, button.down ? 0.34 : button.hovered ? 0.23 : 0.09)
  }
  HoverHandler { cursorShape: Qt.PointingHandCursor }
}
