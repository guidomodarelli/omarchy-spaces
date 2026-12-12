import QtQuick
import QtTest
import ".." as Spaces

TestCase {
  id: testCase
  name: "OverviewSwitch"
  when: windowShown
  width: 160
  height: 80
  visible: true

  Spaces.OverviewSwitch {
    id: slide
    anchors.fill: parent
    duration: 400
    onCommitted: token => desktop.color = token === 1 ? "blue" : "lime"
  }

  Rectangle {
    id: desktop
    parent: slide.contentLayer
    anchors.fill: parent
    color: "red"
  }

  Rectangle {
    id: preview
    parent: slide.windowLayer
    anchors.centerIn: parent
    width: 80
    height: 40
    color: "yellow"
    visible: false
  }

  SignalSpy { id: commits; target: slide; signalName: "committed" }

  function init() {
    slide.cancel()
    preview.visible = false
    desktop.color = "red"
    slide.duration = 400
    commits.clear()
    waitForRendering(slide)
  }

  function test_windowAboveDesktop() {
    preview.visible = true
    waitForRendering(slide)
    const picture = grabImage(slide)
    compare(picture.pixel(5, 5), desktop.color)
    compare(picture.pixel(picture.width / 2, picture.height / 2), preview.color)

    slide.begin(1, 1)
    tryVerify(() => slide.progress > 0 && slide.progress < 1)
    compare(preview.mapToItem(desktop, 0, 0).x, (desktop.width - preview.width) / 2)
    tryVerify(() => slide.progress === 1)
    const settled = grabImage(slide)
    // Al fundir las capas, el redondeo de Qt puede variar un nivel por canal.
    const channelStep = 1.5 / 255
    fuzzyCompare(settled.pixel(5, 5), desktop.color, channelStep)
    fuzzyCompare(settled.pixel(settled.width / 2, settled.height / 2), preview.color, channelStep)
  }

  function test_chain_data() {
    return [{tag: "avanzar", direction: 1}, {tag: "invertir", direction: -1}]
  }

  function test_chain(data) {
    slide.begin(1, 1)
    tryVerify(() => slide.progress > 0.3 && slide.progress < 0.85)
    const position = desktop.mapToItem(slide, 0, 0).x
    verify(position > 0)
    slide.begin(2, data.direction)
    compare(desktop.mapToItem(slide, 0, 0).x, position)
    tryCompare(commits, "count", 2)
    const picture = grabImage(slide)
    verify(picture.red(80, 40) > 0)
    verify(picture.blue(80, 40) > 0)
    tryVerify(() => slide.progress === 1)
    compare(desktop.mapToItem(slide, 0, 0).x, 0)
    compare(grabImage(slide).green(80, 40), 255)
  }

  function test_cancelPendingCapture() {
    slide.begin(1, 1)
    slide.cancel()
    compare(commits.count, 1)
    wait(slide.duration + 80)
    compare(slide.progress, 1)
    compare(commits.count, 1)
    compare(grabImage(slide).blue(80, 40), 255)
  }

  function test_noMotion() {
    slide.duration = 0
    slide.begin(1, 1)
    compare(commits.count, 1)
    compare(slide.progress, 1)
    compare(slide.pendingToken, 0)
  }
}
