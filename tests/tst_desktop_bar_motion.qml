import QtQuick
import QtTest
import ".." as Spaces

TestCase {
  id: testCase
  name: "DesktopBarMotion"
  when: windowShown
  property bool ready: true

  Spaces.DesktopBarMotion {
    id: motion
    removalDuration: 100
    slideDuration: 50
    fadeDuration: 150
    thumbnailsReady: () => testCase.ready
  }
  SignalSpy { id: removals; target: motion; signalName: "removeRequested" }
  SignalSpy { id: captures; target: motion; signalName: "snapshotRequested" }
  SignalSpy { id: reorders; target: motion; signalName: "reorderRequested" }

  function init() {
    motion.interrupt()
    motion.removalDuration = 100
    motion.slideDuration = 50
    ready = true
    removals.clear()
    captures.clear()
    reorders.clear()
  }

  function test_twoRemovalsWithRenumbering() {
    motion.remove(2)
    tryVerify(() => motion.sink > 0 && motion.collapse === 0)
    motion.remove(4)
    compare(removals.signalArguments.map(args => args[0]), [2])
    motion.renumber(4, 3)
    tryVerify(() => motion.collapse > 0)
    motion.interrupt()
    compare(motion.removingId, 0)
    wait(2 * motion.removalDuration + 60)
    compare(removals.signalArguments.map(args => args[0]), [2, 3])
  }

  function test_noRepeatedRemovalAfterConfirmation() {
    motion.remove(2)
    motion.remove(2)
    tryCompare(removals, "count", 1)
    motion.interrupt()
    motion.spacesUpdated()
    compare(removals.signalArguments.map(args => args[0]), [2])
    compare(motion.removingId, 0)
  }

  function test_disappearingDesktop() {
    motion.remove(3)
    motion.renumber(3, 0)
    motion.interrupt()
    compare(removals.count, 0)
    compare(motion.removingId, 0)
  }

  function test_interruptBeforeCapture() {
    motion.reorder("primero")
    motion.interrupt()
    verify(!motion.reordering)
    wait(motion.slideDuration * 2)
    compare(captures.count, 0)
    compare(reorders.signalArguments.map(args => args[0]), ["primero"])
  }

  function test_lateSnapshotEvenWithSameDestination() {
    motion.reorder("rotar")
    tryCompare(captures, "count", 1)
    const old = captures.signalArguments[0][0]
    motion.reorder("rotar")
    tryCompare(captures, "count", 2)
    motion.commitReorder(old, "image://anterior")
    verify(!motion.frozen)
    compare(reorders.count, 1)
    motion.commitReorder(captures.signalArguments[1][0], "image://actual")
    verify(motion.frozen)
    motion.spacesUpdated()
    tryVerify(() => motion.fading)
    motion.interrupt()
    verify(!motion.frozen)
    verify(!motion.reordering)
    wait(motion.fadeDuration + 50)
    compare(reorders.signalArguments.map(args => args[0]), ["rotar", "rotar"])
  }

  function test_interruptBeforeThumbnailsReady() {
    ready = false
    motion.reorder("rotar")
    tryCompare(captures, "count", 1)
    motion.commitReorder(captures.signalArguments[0][0], "image://captura")
    motion.spacesUpdated()
    motion.interrupt()
    ready = true
    verify(!motion.frozen)
    verify(!motion.reordering)
    compare(reorders.count, 1)
  }

  function test_noMotion() {
    motion.removalDuration = 0
    motion.slideDuration = 0
    motion.reorder("rotar")
    motion.remove(2)
    compare(reorders.count, 1)
    compare(removals.count, 1)
    compare(captures.count, 0)
    verify(!motion.reordering)
  }
}
