import QtQuick

Rectangle {
  id: highlight

  required property Item button
  required property int duration
  required property int inset
  property bool positioned: false

  visible: button !== null
  color: Qt.rgba(0.65, 0.65, 0.65, 0.38)
  radius: width / 4

  // Si el modelo se reconstruye, conservar la posición hasta que la grilla
  // termine de ubicar el nuevo botón. En el primer dibujo no hay recorrido.
  function align() {
    if (!button || !button.width || !button.height) return
    const center = button.mapToItem(parent, button.width / 2, button.height / 2)
    height = button.height - inset
    x = center.x - width / 2
    y = center.y - height / 2
    positioned = true
  }

  onButtonChanged: Qt.callLater(align)
  onWidthChanged: Qt.callLater(align)
  onInsetChanged: Qt.callLater(align)
  Connections {
    target: highlight.button
    function onXChanged() { Qt.callLater(highlight.align) }
    function onYChanged() { Qt.callLater(highlight.align) }
    function onWidthChanged() { Qt.callLater(highlight.align) }
    function onHeightChanged() { Qt.callLater(highlight.align) }
  }

  Behavior on x {
    enabled: highlight.positioned
    NumberAnimation { duration: highlight.duration; easing.type: Easing.OutCubic }
  }
  Behavior on y {
    enabled: highlight.positioned
    NumberAnimation { duration: highlight.duration; easing.type: Easing.OutCubic }
  }
}
