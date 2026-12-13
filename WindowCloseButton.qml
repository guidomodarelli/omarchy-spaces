import QtQuick

/**
 * Round "x" that closes a window from Mission Control, centered on the top
 * right corner of its parent (the window's preview): half inside, half
 * outside, like the "x" that removes a space from the bar.
 */
Rectangle {
  id: button

  /** Emitted when the button is clicked. */
  signal activated()
  /** True while the pointer is over the button. */
  readonly property bool hovered: pointer.containsMouse

  x: parent.width - width / 2
  y: -height / 2
  width: 22
  height: 22
  radius: 11
  color: pointer.containsMouse ? "#d0534f" : "#2b3542"
  border.color: "#c9d3de"
  border.width: 1
  z: 3

  Text {
    anchors.centerIn: parent
    text: "x"
    color: "#f3f6fa"
    font.pixelSize: 13
    font.weight: Font.DemiBold
    textFormat: Text.PlainText
  }

  MouseArea {
    id: pointer
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: button.activated()
  }
}
