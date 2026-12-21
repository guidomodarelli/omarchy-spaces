import QtQuick
import QtTest
import ".." as Spaces

TestCase {
  id: testCase
  name: "WindowTitlebar"
  visible: true
  when: windowShown
  width: 360
  height: 64

  Rectangle { id: background; anchors.fill: parent; color: "#172f32" }

  Spaces.WindowTitlebar {
    id: bar
    x: 12
    y: 4
    width: 320
    color: "#3b4252"
  }

  Spaces.WindowFrameStyle { id: frameStyle }
  SignalSpy { id: closeSpy; target: bar; signalName: "closeRequested" }

  function test_decoracionesDelCompositor() {
    const window = { floating: true, fullscreen: 0, tags: ["omarchy-titlebar*"] }
    frameStyle.fields = []
    compare(frameStyle.heightFor(window), 0)
    frameStyle.fields = ["#ff81a1c1", "#ff555555", "2", "#ff3b4252", "30", "12", "#ffd8dee9", "omarchy-titlebar"]
    compare(frameStyle.heightFor(window), 30)
    compare(frameStyle.borderSize, 2)
    compare(frameStyle.titlebarColor, bar.color)
    compare(frameStyle.rounding, 12)
    compare(frameStyle.heightFor(Object.assign({}, window, { floating: false })), 0)
    compare(frameStyle.heightFor(Object.assign({}, window, { fullscreen: 2 })), 0)
    compare(frameStyle.heightFor(Object.assign({}, window, { tags: ["omarchy-titlebar", "pip*"] })), 0)
    compare(frameStyle.heightFor(Object.assign({}, window, { tags: [] })), 0)
    compare(frameStyle.heightFor(null), 0)
  }

  function init() {
    bar.closeEnabled = false
    closeSpy.clear()
    bar.height = 30
    bar.topLeftRadius = 0
    bar.topRightRadius = 0
    bar.title = "Terminal"
    bar.width = 320
  }

  function test_botonesYTitulo() {
    tryVerify(() => bar.visible)
    waitForRendering(bar)
    const original = grabImage(bar)
    compare(original.pixel(17, 15), Qt.color("#ff5f57"))
    compare(original.pixel(39, 15), Qt.color("#febc2e"))
    compare(original.pixel(61, 15), Qt.color("#28c840"))
    compare(original.pixel(71, 15), bar.color)
    bar.title = "Otra ventana"
    waitForRendering(bar)
    const changed = grabImage(bar)
    verify(!original.equals(changed), "Al recorrer ventanas debe cambiar el título")
    compare(original.pixel(17, 15), changed.pixel(17, 15))
  }

  function test_soloElBotonRojoPideCerrar() {
    mouseClick(bar, 17, 15)
    compare(closeSpy.count, 0, "La barra de la transición de escritorio debe ser pasiva")
    bar.closeEnabled = true
    mouseMove(bar, 120, 16)
    mouseClick(bar, 1, 1)
    mouseClick(bar, 39, 15)
    mouseClick(bar, 61, 15)
    compare(closeSpy.count, 0, "La esquina y los otros botones no cierran la ventana")
    mouseClick(bar, 17, 15)
    compare(closeSpy.count, 1)
    mouseMove(bar, 160, 16)
  }

  function test_unionRedondeadaConElContenido() {
    bar.topLeftRadius = 12
    bar.topRightRadius = 12
    waitForRendering(bar)
    const rounded = grabImage(testCase)
    const top = bar.y + bar.height
    compare(rounded.pixel(bar.x + 1, top + 1), bar.color)
    compare(rounded.pixel(bar.x + bar.width - 2, top + 1), bar.color)
    compare(rounded.pixel(bar.x + bar.width / 2, top + 1), background.color)
    compare(rounded.pixel(bar.x + 1, top + 12), background.color)
    bar.topLeftRadius = 0
    bar.topRightRadius = 0
    waitForRendering(bar)
    const square = grabImage(testCase)
    compare(square.pixel(bar.x + 1, top + 1), background.color)
    compare(square.pixel(bar.x + bar.width - 2, top + 1), background.color)
  }

  function test_capturaSinDecoracion() {
    bar.height = 0
    verify(!bar.visible)
    bar.height = 30
    tryVerify(() => bar.visible)
    bar.width = 84
    bar.title = "Título mucho más largo que el ancho de la ventana"
    waitForRendering(bar)
    const narrow = grabImage(bar)
    compare(narrow.width, 84)
    compare(narrow.pixel(61, 15), Qt.color("#28c840"))
  }
}
