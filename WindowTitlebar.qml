pragma ComponentBehavior: Bound

import QtQuick

// La copia Wayland contiene únicamente la superficie del cliente. Esta barra
// reproduce la decoración que Hyprbars dibuja por encima de esa superficie.
Rectangle {
  id: bar
  property bool closeEnabled: false
  signal closeRequested()
  property string title: ""
  property url iconSource: ""
  property color textColor: "white"
  readonly property int padding: 10
  readonly property int buttonSize: 14
  readonly property int buttonGap: 8
  readonly property var buttonColors: ["#ff5f57", "#febc2e", "#28c840"]
  visible: height > 0

  // El cliente recorta sus esquinas superiores. Hyprbars deja allí el
  // color de la barra para que no se vea la ventana que quedó debajo.
  Rectangle {
    y: bar.height
    width: bar.topLeftRadius
    height: width
    color: bar.color
  }
  Rectangle {
    y: bar.height
    anchors.right: parent.right
    width: bar.topRightRadius
    height: width
    color: bar.color
  }

  Item {
    anchors.fill: parent
    clip: true
    Row {
      id: buttons
      x: bar.padding
      anchors.verticalCenter: parent.verticalCenter
      spacing: bar.buttonGap
      Repeater {
        model: bar.buttonColors
        delegate: Rectangle {
          required property var modelData
          width: bar.buttonSize
          height: width
          radius: width / 2
          color: modelData
        }
      }
    }
    MouseArea {
      id: closeControl
      x: buttons.x
      y: buttons.y
      width: bar.buttonSize
      height: width
      enabled: bar.closeEnabled
      hoverEnabled: enabled
      cursorShape: Qt.PointingHandCursor
      onClicked: bar.closeRequested()
      Text {
        anchors.centerIn: parent
        visible: closeControl.containsMouse
        text: "×"
        textFormat: Text.PlainText
        font.pixelSize: 12
        font.weight: Font.Bold
        color: "#4d0000"
      }
    }
    Image {
      id: icon
      x: buttons.x + buttons.width + bar.padding
      anchors.verticalCenter: parent.verticalCenter
      height: Math.max(0, bar.height - bar.padding)
      width: status === Image.Ready ? height : 0
      source: bar.iconSource
      sourceSize: Qt.size(height, height)
      fillMode: Image.PreserveAspectFit
    }
    Text {
      x: icon.x + icon.width + (icon.width ? bar.buttonGap : 0)
      anchors.verticalCenter: parent.verticalCenter
      width: Math.max(0, parent.width - x - bar.padding)
      text: bar.title
      color: bar.textColor
      textFormat: Text.PlainText
      font.family: "monospace"
      font.pixelSize: 12
      elide: Text.ElideRight
    }
  }
}
