import QtQuick
import "lib/layout.mjs" as Layout

/**
 * The two Mission Control layouts (spaces bar small and enlarged) for the same
 * windows, computed in a WorkerScript so a relayout never freezes the view.
 *
 * Some changes are computed at once, on the main thread, because there is no
 * earlier layout to keep showing meanwhile: the first one, the ones while
 * `synchronous` is true (the view opening or closing) and a change in the
 * number of windows (the old layout has no place for the new set). The rest,
 * such as Hyprland retiling the windows after a close, goes to the worker;
 * until it answers the previous layout stays, and an answer that a newer
 * request already replaced is dropped.
 */
QtObject {
  id: asyncLayout

  /** Real place and size of each window (see Layout.exposeLayout). */
  property var sizes: []
  /** Free area with the spaces bar small and enlarged. */
  property var smallSpace
  property var enlargedSpace
  /** Compute every change at once instead of in the worker. */
  property bool synchronous: false

  /** Place of each window with the bar small and enlarged. */
  property var small: []
  property var enlarged: []

  // Number of the latest request: a worker answer counts only if it is the latest.
  property int token: 0
  // Inputs of the latest request, to skip one that changes nothing.
  property string requestedKey: ""

  property WorkerScript worker: WorkerScript {
    source: "lib/layout-worker.mjs"
    onMessage: answer => {
      if (answer.token !== asyncLayout.token) return
      asyncLayout.small = answer.small
      asyncLayout.enlarged = answer.enlarged
    }
  }

  function inputsKey() {
    return JSON.stringify([sizes, smallSpace, enlargedSpace])
  }

  /** Computes the layouts on the main thread and drops any pending answer. */
  function computeNow() {
    token++
    requestedKey = inputsKey()
    if (!smallSpace || !enlargedSpace) return
    small = Layout.exposeLayout(sizes ?? [], smallSpace)
    enlarged = Layout.exposeLayout(sizes ?? [], enlargedSpace)
  }

  function request() {
    if (synchronous || worker.ready !== true || (sizes ?? []).length !== small.length || !smallSpace || !enlargedSpace) {
      computeNow()
      return
    }
    const key = inputsKey()
    if (key === requestedKey) return
    requestedKey = key
    token++
    worker.sendMessage({ token, sizes, smallSpace, enlargedSpace })
  }

  // One request per event-loop turn, even if several inputs change together;
  // a different number of windows is laid out in the same turn, so no frame
  // shows the new set with the old places.
  onSizesChanged: {
    if ((sizes ?? []).length !== small.length) computeNow()
    else Qt.callLater(request)
  }
  onSmallSpaceChanged: Qt.callLater(request)
  onEnlargedSpaceChanged: Qt.callLater(request)
  onSynchronousChanged: Qt.callLater(request)
  Component.onCompleted: computeNow()
}
