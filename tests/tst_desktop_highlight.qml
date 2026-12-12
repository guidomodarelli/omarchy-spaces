import QtQuick
import QtTest
import ".." as Spaces

TestCase {
  name: "DesktopHighlight"
  visible: true
  width: 100
  height: 100
  when: windowShown

  Rectangle { anchors.fill: parent; color: "black" }
  Item { id: first; width: 20; height: 26 }
  Item { id: second; x: 21; width: 20; height: 26 }
  Item { id: below; y: 28; width: 26; height: 26 }

  Spaces.DesktopHighlight {
    id: highlight
    width: 20
    inset: 4
    duration: 220
    button: null
  }

  function init() {
    highlight.duration = 0
    highlight.button = first
    tryCompare(highlight, "x", 0)
    tryCompare(highlight, "y", 2)
    highlight.duration = 220
  }

  function test_activeDesktop() {
    verify(highlight.visible)
    verify(highlight.color.a > 0 && highlight.color.a < 1)
    compare(highlight.color.r, highlight.color.g)
    compare(highlight.color.g, highlight.color.b)
    waitForRendering(highlight)
    const rendered = grabImage(highlight)
    verify(rendered.red(10, 10) > 0)
    compare(rendered.pixel(10, 21), rendered.pixel(10, 10))
    highlight.button = null
    verify(!highlight.visible)
  }

  function test_reverseWhileSliding() {
    highlight.button = second
    tryVerify(() => highlight.x > 0 && highlight.x < second.x)
    highlight.button = first
    tryCompare(highlight, "x", 0)
  }

  function test_vertical() {
    highlight.button = below
    tryVerify(() => highlight.y > 2 && highlight.y < 30)
    tryCompare(highlight, "y", 30)
    compare(highlight.x, 3)
  }

  function test_noMotion() {
    highlight.duration = 0
    highlight.button = second
    highlight.align()
    compare(highlight.x, second.x)
  }
}
