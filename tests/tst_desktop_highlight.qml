import QtQuick
import QtTest
import ".." as Spaces

TestCase {
  name: "DesktopHighlight"
  visible: true
  width: 20
  height: 22
  when: windowShown

  Rectangle { anchors.fill: parent; color: "black" }

  Spaces.DesktopHighlight {
    id: highlight
    anchors.fill: parent
    current: false
  }

  function test_activeDesktop() {
    verify(!highlight.visible)
    highlight.current = true
    verify(highlight.visible)
    verify(highlight.color.a > 0 && highlight.color.a < 1)
    compare(highlight.color.r, highlight.color.g)
    compare(highlight.color.g, highlight.color.b)
    waitForRendering(highlight)
    const rendered = grabImage(highlight)
    verify(rendered.red(10, 10) > 0)
    compare(rendered.pixel(10, 21), rendered.pixel(10, 10))
    highlight.current = false
    verify(!highlight.visible)
  }
}
