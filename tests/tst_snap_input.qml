import QtQuick
import QtTest
import ".." as Spaces

TestCase {
  id: testCase
  name: "SnapInput"
  when: windowShown
  width: 600
  height: 400
  visible: true

  Spaces.SnapInput {
    id: input
    anchors.fill: parent
    mode: "picker"
    picker: selector
    MouseArea {
      id: selector
      x: 140
      y: 30
      width: 320
      height: 130
    }
  }

  SignalSpy { id: closed; target: input; signalName: "dismissed" }
  SignalSpy { id: clicked; target: selector; signalName: "clicked" }

  function init() {
    closed.clear()
    clicked.clear()
    input.mode = "picker"
    input.forceActiveFocus()
  }

  function test_observedRelease() {
    input.releasedOutside(140, 30)
    input.releasedOutside(459, 159)
    compare(closed.count, 0)
    for (const [x, y] of [[139, 100], [250, 29], [460, 90], [250, 160]]) {
      input.releasedOutside(x, y)
      compare(closed.count, 1)
      closed.clear()
    }
  }

  function test_clickWithoutObserver() {
    mouseClick(selector, 20, 50)
    compare(clicked.count, 1)
    compare(closed.count, 0)
    mouseClick(input, 250, 200)
    compare(closed.count, 1)
  }

  function test_superDragKeepsPicker() {
    keyPress(Qt.Key_Super_L)
    compare(closed.count, 0)
    input.mode = "drag"
    input.releasedOutside(5, 10)
    keyRelease(Qt.Key_Super_L)
    compare(closed.count, 0)
  }

  function test_escapeAndLateRelease() {
    keyClick(Qt.Key_Escape)
    compare(closed.count, 1)
    input.mode = "assist"
    input.releasedOutside(500, 250)
    compare(closed.count, 1)
    keyClick(Qt.Key_Escape)
    compare(closed.count, 2)
  }
}
