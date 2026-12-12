import QtQuick

// Capturar como una unidad la grilla, sus ventanas y la imagen que todavía
// sale. Un gesto consecutivo o inverso parte del cuadro que se estaba viendo.
Item {
  id: transition
  required property int duration
  readonly property alias contentLayer: incoming
  readonly property alias windowLayer: windows
  readonly property real shift: width * 0.25
  property int direction: 1
  property real progress: 1
  property int pendingToken: 0
  signal committed(int token)

  function commitPending() {
    if (!pendingToken) return
    const token = pendingToken
    pendingToken = 0
    committed(token)
  }

  function cancel() {
    motion.stop()
    outgoing.source = ""
    progress = 1
    commitPending()
  }

  function begin(token, nextDirection) {
    motion.stop()
    commitPending()
    pendingToken = token
    if (!duration) {
      cancel()
      return
    }

    const captured = grabToImage(result => {
      if (pendingToken !== token) return
      outgoing.source = result.url
      direction = nextDirection
      progress = 0
      commitPending()
      motion.start()
    })
    if (!captured) cancel()
  }

  NumberAnimation {
    id: motion
    target: transition
    property: "progress"
    to: 1
    duration: transition.duration
    easing.type: Easing.OutCubic
    onFinished: outgoing.source = ""
  }

  Item {
    id: incoming
    anchors.fill: parent
    opacity: transition.progress
    transform: Translate { x: transition.direction * transition.shift * (1 - transition.progress) }

    // La grilla se agrega a incoming desde Overview.qml. Un orden explícito
    // mantiene las ventanas sobre el fondo aunque Qt agregue la grilla al final.
    Item {
      id: windows
      anchors.fill: parent
      z: 1
    }
  }

  Image {
    id: outgoing
    anchors.fill: parent
    opacity: 1 - transition.progress
    transform: Translate { x: -transition.direction * transition.shift * transition.progress }
    cache: false
    smooth: false
  }
}
