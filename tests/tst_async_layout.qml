import QtQuick
import QtTest
import ".." as Spaces
import "../lib/layout.mjs" as Layout

// Verifies AsyncLayout, which computes the Mission Control layouts in a
// WorkerScript once the view is open: the first layout and a change in the
// number of windows are ready at once, a retile arrives from the worker with
// the same places the main thread would compute, an answer replaced by a
// newer request is dropped, and with `synchronous` everything is immediate.
TestCase {
  id: testCase
  name: "AsyncLayout"
  when: windowShown

  readonly property var smallSpace: ({ width: 1792, height: 700, gap: 24, labelHeight: 30, maximumScale: 0.8 })
  readonly property var enlargedSpace: ({ width: 1792, height: 560, gap: 24, labelHeight: 30, maximumScale: 0.8 })

  Component {
    id: layoutComponent
    Spaces.AsyncLayout {
      smallSpace: testCase.smallSpace
      enlargedSpace: testCase.enlargedSpace
    }
  }

  /** Hyprland's dwindle spiral of count windows, shifted by offset. */
  function dwindle(count, offset) {
    const boxes = []
    let free = { x: 10 + offset, y: 10, width: 1900, height: 1060 }
    for (let index = 0; index < count; index++) {
      if (index === count - 1) { boxes.push(free); break }
      const vertical = index % 2 === 0
      boxes.push(vertical ? Object.assign({}, free, { width: free.width / 2 - 5 }) : Object.assign({}, free, { height: free.height / 2 - 5 }))
      free = vertical
        ? Object.assign({}, free, { x: free.x + free.width / 2 + 5, width: free.width / 2 - 5 })
        : Object.assign({}, free, { y: free.y + free.height / 2 + 5, height: free.height / 2 - 5 })
    }
    return boxes
  }

  function expected(sizes, space) { return JSON.stringify(Layout.exposeLayout(sizes, space)) }

  function create(sizes) {
    const layout = createTemporaryObject(layoutComponent, testCase, { sizes })
    verify(layout)
    tryVerify(() => layout.worker.ready === true, 2000, "The worker must load")
    return layout
  }

  function test_firstLayoutIsImmediate() {
    const sizes = dwindle(6, 0)
    const layout = createTemporaryObject(layoutComponent, testCase, { sizes })
    compare(JSON.stringify(layout.small), expected(sizes, smallSpace), "The first layout must be ready at once")
    compare(JSON.stringify(layout.enlarged), expected(sizes, enlargedSpace))
  }

  function test_retileArrivesFromTheWorker() {
    const layout = create(dwindle(12, 0))
    const before = JSON.stringify(layout.small)
    const moved = dwindle(12, 40)
    layout.sizes = moved
    compare(JSON.stringify(layout.small), before, "Until the worker answers, the previous layout stays")
    tryCompare(layout, "small", JSON.parse(expected(moved, smallSpace)), 3000, "The worker must deliver the same places")
    compare(JSON.stringify(layout.enlarged), expected(moved, enlargedSpace))
  }

  function test_differentCountIsImmediate() {
    const layout = create(dwindle(12, 0))
    const fewer = dwindle(11, 0)
    layout.sizes = fewer
    compare(JSON.stringify(layout.small), expected(fewer, smallSpace), "A window less must be laid out at once")
  }

  function test_replacedAnswerIsDropped() {
    const layout = create(dwindle(9, 0))
    // A retile goes to the worker, and a window closes before it answers.
    layout.sizes = dwindle(9, 20)
    wait(0)
    const fewer = dwindle(8, 0)
    layout.sizes = fewer
    compare(JSON.stringify(layout.small), expected(fewer, smallSpace))
    // Give the worker's answer to the retile time to arrive.
    wait(500)
    compare(JSON.stringify(layout.small), expected(fewer, smallSpace), "An older answer must not overwrite the latest layout")
  }

  function test_synchronousSkipsTheWorker() {
    const layout = create(dwindle(9, 0))
    layout.synchronous = true
    wait(0)
    const moved = dwindle(9, 30)
    layout.sizes = moved
    wait(0)
    compare(JSON.stringify(layout.small), expected(moved, smallSpace), "With synchronous it must not wait for the worker")
  }
}
