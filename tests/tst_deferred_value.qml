import QtQuick
import QtTest
import ".." as Spaces

// Verifies DeferredValue, which keeps Mission Control from recomputing its
// layout once per window when Hyprland reports their geometry one by one:
// several changes in a row publish once, an identical value is not published
// again and an immediate change applies without waiting.
TestCase {
  id: testCase
  name: "DeferredValue"

  Component {
    id: deferredComponent
    Spaces.DeferredValue {
      immediate: (previous, next) => (previous?.length ?? -1) !== next.length
    }
  }

  SignalSpy { id: valueSpy; signalName: "valueChanged" }

  function createDeferred(source) {
    const deferred = createTemporaryObject(deferredComponent, testCase, { source })
    valueSpy.clear()
    valueSpy.target = deferred
    return deferred
  }

  function test_publishesTheSourceOfCreation() {
    const deferred = createDeferred([{ x: 1 }])
    compare(deferred.value, [{ x: 1 }], "The first value must be available at once")
  }

  function test_batchOfChangesPublishesOnce() {
    const deferred = createDeferred([{ x: 0 }, { x: 0 }])
    for (let step = 1; step <= 10; step++) deferred.source = [{ x: step }, { x: step }]
    compare(valueSpy.count, 0, "Changes of the same batch must wait for the end of the turn")
    compare(deferred.value, [{ x: 0 }, { x: 0 }])
    tryCompare(valueSpy, "count", 1)
    compare(deferred.value, [{ x: 10 }, { x: 10 }], "The published value must be the latest one")
    wait(50)
    compare(valueSpy.count, 1, "Ten changes in a row must publish a single time")
  }

  function test_identicalValueIsNotPublished() {
    const deferred = createDeferred([{ x: 5 }])
    deferred.source = [{ x: 5 }]
    wait(50)
    compare(valueSpy.count, 0, "A copy of the same value must not recompute what depends on it")
  }

  function test_immediateChangeAppliesAtOnce() {
    const deferred = createDeferred([{ x: 1 }, { x: 2 }])
    deferred.source = [{ x: 1 }]
    compare(valueSpy.count, 1, "A window leaving the grid must apply without waiting")
    compare(deferred.value, [{ x: 1 }])
  }
}
