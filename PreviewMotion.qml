import QtQuick

// La selección ya se confirmó en Hyprland. Esta capa solo acompaña el
// regreso al escritorio y se puede invertir sin volver a cambiar el foco.
Rectangle {
  id: motion
  required property int entryDuration
  required property int returnDuration
  readonly property real targetScale: 0.94
  property real desktopScale: 1
  property real progress: 0
  readonly property bool returning: leave.running
  readonly property bool zooming: enter.running || returning
  signal finished()

  // Fundir la escena completa una vez que la captura coincide en tamaño con
  // el escritorio real. Hacerlo antes duplicaría los bordes y los textos.
  readonly property real fadeStart: 0.72
  opacity: Math.min(1, (1 - progress) / (1 - fadeStart))
  layer.enabled: opacity > 0 && opacity < 1

  function present() {
    leave.stop()
    if (!entryDuration) {
      desktopScale = targetScale
      progress = 0
      return
    }
    enter.restart()
  }

  function finish() {
    enter.stop()
    if (!returnDuration || desktopScale === 1) {
      finished()
      return
    }
    leave.start()
  }

  function reset() {
    enter.stop()
    leave.stop()
    desktopScale = 1
    progress = 0
  }

  ParallelAnimation {
    id: enter
    NumberAnimation {
      target: motion
      property: "desktopScale"
      to: motion.targetScale
      duration: motion.entryDuration
      easing.type: Easing.InOutSine
    }
    NumberAnimation {
      target: motion
      property: "progress"
      to: 0
      duration: motion.returnDuration
      easing.type: Easing.OutCubic
    }
  }

  ParallelAnimation {
    id: leave
    NumberAnimation {
      target: motion
      property: "desktopScale"
      to: 1
      duration: motion.returnDuration
      easing.type: Easing.OutCubic
    }
    NumberAnimation {
      target: motion
      property: "progress"
      to: 1
      duration: motion.returnDuration
    }
    onFinished: motion.finished()
  }
}
