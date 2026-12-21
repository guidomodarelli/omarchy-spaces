import QtQuick

// Solo se cargan la selección y las ventanas que todavía se están fundiendo.
// Una captura tardía no puede reemplazar una elección posterior.
Loader {
  id: fade
  required property bool selected
  required property bool highlighted
  required property bool presented
  required property int duration
  required property int captureTimeout
  readonly property bool captured: item?.captured ?? false
  readonly property bool available: selected && captured
  signal prepared()

  active: selected || highlighted || opacity > 0
  enabled: selected && highlighted
  z: highlighted ? 1 : 0
  opacity: highlighted && presented ? 1 : 0

  onAvailableChanged: if (available) prepared()
  // Si el cliente no entrega su imagen, identificarlo por el marco y el título.
  Timer {
    interval: fade.captureTimeout
    running: fade.selected && !fade.captured && !fade.highlighted
    onTriggered: if (fade.selected) fade.prepared()
  }

  // Al volver atrás a mitad del fundido, retomar la opacidad visible.
  Behavior on opacity {
    enabled: fade.duration > 0
    NumberAnimation { duration: fade.duration; easing.type: Easing.InOutSine }
  }
}
