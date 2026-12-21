import QtQuick
import QtTest
import ".." as Spaces

TestCase {
  id: testCase
  name: "PreviewFade"
  when: windowShown
  visible: true
  width: 100
  height: 60

  property int selected: -1
  property int highlighted: -1
  property bool secondReady: false
  property int duration: 240

  Repeater {
    id: choices
    model: ["red", "blue"]
    delegate: Spaces.PreviewFade {
      id: option
      required property int index
      required property string modelData
      anchors.fill: parent
      selected: testCase.selected === index
      highlighted: testCase.highlighted === index
      presented: true
      duration: testCase.duration
      captureTimeout: 450
      onPrepared: testCase.highlighted = index
      sourceComponent: Rectangle {
        readonly property bool captured: option.index === 0 || testCase.secondReady
        color: option.modelData
      }
    }
  }

  function init() {
    duration = 0
    selected = -1
    highlighted = -1
    secondReady = false
    tryVerify(() => !choices.itemAt(0).active && !choices.itemAt(1).active)
    selected = 0
    tryCompare(choices.itemAt(0), "opacity", 1)
    duration = 240
  }

  function test_fundidoAlRecibirLaNuevaImagen() {
    const first = choices.itemAt(0)
    const second = choices.itemAt(1)
    selected = 1
    compare(first.opacity, 1)
    verify(!first.enabled)
    compare(second.opacity, 0)
    compare(highlighted, 0)
    secondReady = true
    tryVerify(() => second.opacity > 0.1 && second.opacity < 0.8 && first.opacity > 0)
    const frame = grabImage(testCase)
    verify(frame.red(50, 30) > 0 && frame.blue(50, 30) > 0)
    tryCompare(second, "opacity", 1)
    tryCompare(first, "active", false)
    verify(second.enabled)
    compare(grabImage(testCase).blue(50, 30), 255)
  }

  function test_volverDuranteElFundido() {
    const first = choices.itemAt(0)
    secondReady = true
    selected = 1
    tryVerify(() => first.opacity > 0.2 && first.opacity < 0.8)
    const blended = first.opacity
    selected = 0
    compare(first.opacity, blended)
    tryCompare(first, "opacity", 1)
    tryCompare(choices.itemAt(1), "active", false)
    compare(highlighted, 0)
  }

  function test_capturaTardiaDeUnaSeleccionCancelada() {
    selected = 1
    selected = 0
    secondReady = true
    wait(choices.itemAt(1).captureTimeout + 50)
    compare(highlighted, 0)
    compare(choices.itemAt(0).opacity, 1)
    verify(!choices.itemAt(1).active)
  }

  function test_sinAnimaciones() {
    duration = 0
    secondReady = true
    selected = 1
    compare(choices.itemAt(1).opacity, 1)
    verify(!choices.itemAt(0).active)
  }

  function test_sinImagenDelCliente() {
    duration = 0
    selected = 1
    tryCompare(testCase, "highlighted", 1)
    compare(choices.itemAt(1).opacity, 1)
    verify(!choices.itemAt(1).captured)
  }
}
