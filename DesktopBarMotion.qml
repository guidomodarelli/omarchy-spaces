import QtQuick

// Una eliminación o un reordenamiento ya confirmado se ejecuta exactamente
// una vez, tanto al terminar el efecto como al llegar otra interacción.
Item {
  id: motion

  required property int removalDuration
  required property int slideDuration
  required property int fadeDuration
  required property var thumbnailsReady
  signal removeRequested(int workspaceId)
  signal snapshotRequested(var request)
  signal reorderRequested(string command)
  signal resetDrag()

  property int removingId: 0
  property real sink: 0
  property real collapse: 0
  property bool reordering: false
  property var pendingReorder: null
  property url snapshot: ""
  property real snapshotOpacity: 1
  readonly property bool frozen: snapshot.toString() !== ""
  readonly property bool fading: unfreeze.running
  readonly property int acknowledgementTimeout: 1500
  readonly property int snapshotTimeout: 800
  readonly property int pollInterval: 30

  function interrupt() {
    if (removal.running) {
      removal.stop()
      submitRemoval()
    }
    if (removingId) clearRemoval()
    if (pendingReorder) commitReorder(pendingReorder, "")
    else if (reordering) clearReorder()
  }

  function remove(workspaceId) {
    if (!(workspaceId > 0) || removingId === workspaceId) return
    interrupt()
    removingId = workspaceId
    if (removalDuration > 0) removal.start()
    else submitRemoval()
  }

  function renumber(previous, current) {
    if (!removal.running || removingId !== previous) return
    if (current > 0) removingId = current
    else clearRemoval()
  }

  function submitRemoval() {
    if (!removingId || acknowledgement.running) return
    acknowledgement.restart()
    removeRequested(removingId)
  }

  function clearRemoval() {
    removal.stop()
    acknowledgement.stop()
    removingId = 0
    sink = 0
    collapse = 0
  }

  SequentialAnimation {
    id: removal
    NumberAnimation {
      target: motion
      property: "sink"
      to: 1
      duration: motion.removalDuration
      easing.type: Easing.OutCubic
    }
    NumberAnimation {
      target: motion
      property: "collapse"
      to: 1
      duration: motion.removalDuration
      easing.type: Easing.OutCubic
    }
    onFinished: motion.submitRemoval()
  }

  Timer {
    id: acknowledgement
    interval: motion.acknowledgementTimeout
    onTriggered: motion.clearRemoval()
  }

  function reorder(command) {
    interrupt()
    if (!command) {
      resetDrag()
      return
    }
    reordering = true
    pendingReorder = { command }
    if (slideDuration > 0) slide.restart()
    else commitReorder(pendingReorder, "")
  }

  // Comparar la petición, no el texto del comando. Dos gestos consecutivos
  // pueden pedir la misma rotación y sus capturas llegar fuera de orden.
  function commitReorder(request, image) {
    if (!request || request !== pendingReorder) return
    pendingReorder = null
    if (image) {
      snapshot = image
      deadline.restart()
    } else clearReorder()
    reorderRequested(request.command)
  }

  function spacesUpdated() {
    if (acknowledgement.running) clearRemoval()
    if (!frozen || fading) return
    // Los identificadores ya cambiaron. El anterior pertenece a otra miniatura.
    resetDrag()
    readyPoll.restart()
  }

  function clearReorder() {
    slide.stop()
    deadline.stop()
    readyPoll.stop()
    unfreeze.stop()
    pendingReorder = null
    reordering = false
    snapshot = ""
    snapshotOpacity = 1
    resetDrag()
  }

  Timer {
    id: slide
    interval: motion.slideDuration
    onTriggered: {
      deadline.restart()
      motion.snapshotRequested(motion.pendingReorder)
    }
  }

  Timer {
    id: deadline
    interval: motion.snapshotTimeout
    onTriggered: {
      if (motion.pendingReorder) motion.commitReorder(motion.pendingReorder, "")
      else motion.clearReorder()
    }
  }

  Timer {
    id: readyPoll
    interval: motion.pollInterval
    repeat: true
    onTriggered: {
      if (!motion.thumbnailsReady()) return
      stop()
      unfreeze.start()
    }
  }

  NumberAnimation {
    id: unfreeze
    target: motion
    property: "snapshotOpacity"
    to: 0
    duration: motion.fadeDuration
    easing.type: Easing.OutCubic
    onFinished: motion.clearReorder()
  }
}
