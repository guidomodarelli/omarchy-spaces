import QtQuick
import QtTest
import ".." as Spaces

TestCase {
  name: "WorkspaceExit"
  when: windowShown

  Spaces.WorkspaceExit {
    id: transition
    zoomDuration: 160
    settleDuration: 80
    fadeDuration: 160
  }
  SignalSpy { id: closed; target: transition; signalName: "finished" }
  readonly property rect miniature: Qt.rect(80, 10, 140, 85)

  function init() {
    transition.cancel()
    transition.zoomDuration = 160
    transition.settleDuration = 80
    transition.fadeDuration = 160
    closed.clear()
  }

  function verifyCancelled() {
    transition.cancel()
    verify(!transition.active)
    compare(transition.fade, 1)
    compare(transition.progress, 0)
    transition.arrived(2)
    wait(transition.zoomDuration + transition.settleDuration + transition.fadeDuration + 60)
    compare(closed.count, 0)
    verify(!transition.active)
    compare(transition.fade, 1)
  }

  function test_interruptZoom() {
    transition.start(1, 2, miniature)
    transition.arrived(2)
    tryVerify(() => transition.progress > 0 && transition.progress < 1)
    verifyCancelled()
  }

  function test_interruptWaitingForWorkspace() {
    transition.start(1, 2, miniature)
    tryVerify(() => transition.progress === 1)
    verifyCancelled()
  }

  function test_interruptSettle() {
    transition.start(1, 2, miniature)
    tryVerify(() => transition.progress === 1)
    transition.arrived(2)
    compare(transition.fade, 1)
    verifyCancelled()
  }

  function test_interruptFade() {
    transition.start(1, 2, miniature)
    transition.arrived(2)
    tryVerify(() => transition.fade < 1 && transition.fade > 0)
    verifyCancelled()
  }

  function test_latestDestinationWins() {
    transition.start(1, 2, miniature)
    transition.arrived(2)
    tryVerify(() => transition.fade < 1)
    transition.start(2, 3, miniature)
    transition.arrived(2)
    wait(transition.zoomDuration + transition.fadeDuration + 80)
    compare(closed.count, 0)
    compare(transition.destination, 3)
    compare(transition.fade, 1)
    transition.arrived(3)
    tryCompare(closed, "count", 1)
    verify(!transition.active)
  }

  function test_noMotion() {
    transition.zoomDuration = 0
    transition.settleDuration = 0
    transition.fadeDuration = 0
    transition.start(1, 2, miniature)
    verify(!transition.zooming)
    transition.arrived(2)
    compare(closed.count, 1)
    verify(!transition.active)
  }
}
