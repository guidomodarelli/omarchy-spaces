import QtQuick
import QtTest
import ".." as Spaces

// Verifies the "x" that closes a window from Mission Control: it is centered
// on the top left corner of the preview, reports the hover and emits
// activated on click.
TestCase {
  id: testCase
  name: "WindowCloseButton"
  when: windowShown
  width: 240
  height: 140
  visible: true

  Rectangle {
    id: preview
    x: 30
    y: 20
    width: 160
    height: 100

    Spaces.WindowCloseButton { id: button }
  }

  SignalSpy { id: activatedSpy; target: button; signalName: "activated" }

  function test_cornerHoverAndClick() {
    compare(button.x + button.width / 2, 0, "The x must be centered on the window's left edge")
    compare(button.y + button.height / 2, 0, "The x must be centered on the window's top edge")
    mouseMove(button, button.width / 2, button.height / 2)
    tryCompare(button, "hovered", true)
    mouseClick(button, button.width / 2, button.height / 2)
    compare(activatedSpy.count, 1, "A click on the x must ask to close the window once")
    mouseMove(preview, preview.width - 10, preview.height - 10)
    tryCompare(button, "hovered", false)
  }
}
