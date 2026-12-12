import QtQuick

// La navegación se confirma al elegir un escritorio. Solo la presentación
// espera a que terminen el zoom y la entrada de las ventanas de Hyprland.
Item {
  id: exitView

  required property int zoomDuration
  required property int settleDuration
  required property int fadeDuration
  property int destination: 0
  property int departing: 0
  property rect thumbnail: Qt.rect(0, 0, 0, 0)
  property real progress: 0
  property real fade: 1
  property bool waiting: false
  readonly property bool active: destination > 0
  readonly property bool zooming: active && departing > 0
  signal finished()

  function start(origin, target, rect) {
    cancel()
    waiting = true
    destination = target
    if (rect && zoomDuration > 0) {
      departing = origin
      thumbnail = rect
      zoom.start()
    }
  }

  // La espera de Hyprland puede solaparse con el zoom. Ninguna de las
  // dos tareas conserva el derecho a cerrar una vista que se reabrió.
  function arrived(workspaceId) {
    if (!active || !waiting || workspaceId !== destination) return
    waiting = false
    if (zooming && settleDuration > 0) settle.start()
    else fadeWhenReady()
  }

  function fadeWhenReady() {
    if (!active || waiting || zoom.running || settle.running || fadeOut.running) return
    if (fadeDuration > 0) fadeOut.start()
    else finish()
  }

  function finish() {
    if (!active) return
    cancel()
    finished()
  }

  function cancel() {
    destination = 0
    zoom.stop()
    settle.stop()
    fadeOut.stop()
    waiting = false
    departing = 0
    progress = 0
    fade = 1
  }

  NumberAnimation {
    id: zoom
    target: exitView
    property: "progress"
    to: 1
    duration: exitView.zoomDuration
    easing.type: Easing.Bezier
    easing.bezierCurve: [0.25, 0.1, 0.25, 1.0, 1.0, 1.0]
    onFinished: exitView.fadeWhenReady()
  }

  Timer {
    id: settle
    interval: exitView.settleDuration
    onTriggered: exitView.fadeWhenReady()
  }

  NumberAnimation {
    id: fadeOut
    target: exitView
    property: "fade"
    to: 0
    duration: exitView.fadeDuration
    easing.type: Easing.OutCubic
    onFinished: exitView.finish()
  }
}
