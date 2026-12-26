import QtQuick
import QtQuick.Effects
import QtTest
import Quickshell
import Quickshell.Wayland
import qs.Ui
import "Plugin" as Plugin
import "plugins/menu" as Native
import "plugins/notifications" as Notices

// El menú instalado usa un WheelHandler distinto del desplazamiento de Qt
// que usa Inicio. El recorrido de rueda debe llegar una sola vez a cada uno.
ShellRoot {
  id: test
  PluginBarApi {
    id: api
    moduleName: "gmodarelli.spaces"
    pluginId: moduleName
  }
  Plugin.Spaces { id: service }
  Component.onCompleted: {
    service.shell = api
    service.manifest = {id: api.pluginId, __sourceDir: Quickshell.env("HOME") + "/.config/omarchy/plugins/" + api.pluginId}
  }
  Native.Menu { id: menu; omarchyPath: Quickshell.env("OMARCHY_PATH") }

  // Dos listas en la misma ventana y una zona de acciones con rueda.
  PanelWindow {
    id: panel
    visible: false
    implicitWidth: 480
    implicitHeight: 200
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    Notices.Toast {
      id: toast
      z: 1
      visible: false
      hovered: true
      property int dismissals: 0
      row: ({summary: "El proceso falló: xdg-desktop-portal-hyprland", body: "Diagnosticar"})
      onDismissed: dismissals++
    }
    Plugin.NotificationClose { id: closeControl; toast: toast }
    component Targets: ListView {
      id: results
      width: 160
      height: 200
      model: 100
      delegate: Item { width: 160; height: 40 }
      WheelHandler {
        target: null
        onWheel: event => results.contentY -= event.angleDelta.y
      }
    }
    Row {
      Targets { id: firstList }
      Targets { id: secondList }
      MouseArea {
        id: actions
        width: 160
        height: 200
        property int steps: 0
        onWheel: event => steps += event.angleDelta.y
      }
    }
  }

  function findList(item) {
    if (item instanceof ListView) return item
    for (const child of item?.children ?? []) {
      const list = findList(child)
      if (list) return list
    }
    return null
  }

  Plugin.CaptureFrame { id: frame; captured: false }

  TestCase {
    name: "Desplazamiento"
    when: true

    function initTestCase() {
      const loader = service.children.find(child => child instanceof Plugin.ScrollService)
      tryVerify(() => loader?.item, 10000)
    }

    function test_cierreDeAvisos() {
      panel.visible = true
      toast.visible = true
      tryVerify(() => closeControl.button?.visible && panel.contentItem.Window.active)
      const button = closeControl.button
      verify(button.width >= 32 && button.height >= 28)
      verify(closeControl.mark.font.pixelSize >= 22)
      mouseClick(button, 3, button.height / 2)
      compare(toast.dismissals, 1)
      console.log("Cierre de aviso verificado")
      toast.visible = false
      panel.visible = false
    }

    function test_fondoEsperaLaCaptura() {
      compare(frame.color.a, 0)
      frame.captured = true
      compare(frame.color.a, 1)
      frame.captured = false
      compare(frame.color.a, 0)
    }

    function test_cambiarDeLista() {
      panel.visible = true
      tryVerify(() => panel.contentItem.Window.active && firstList.contentHeight > firstList.height)
      mouseWheel(firstList, 50, 50, 0, -120)
      compare(firstList.contentY, 120)
      mouseWheel(firstList, 50, 50, 0, -120)
      verify(firstList.contentY > 240)
      mouseWheel(secondList, 50, 50, 0, -120)
      compare(secondList.contentY, 120)
      mouseWheel(actions, 50, 50, 0, -120)
      mouseWheel(actions, 50, 50, 0, -120)
      compare(actions.steps, -240)
      panel.visible = false
      console.log("Cambio de lista verificado")
    }

    function test_menuDeOmarchy() {
      const layouts = ["appearance.workspace-layout", "appearance.workspace-layout.dwindle",
                       "appearance.workspace-layout.scrolling"]
      tryVerify(() => layouts.every(id => menu.item(id) && !menu.isVisible(menu.item(id))))
      verify(menu.isVisible(menu.item("appearance")))
      menu.openDmenu({mode: "select", options: Array.from({length: 120}, (_, index) => "Opción " + index),
                      width: 400, maxHeight: 360})
      const menuPanel = menu.data.find(item => item instanceof PanelWindow)
      tryVerify(() => menuPanel?.visible && menuPanel.contentRevealed && menuPanel.contentItem.Window.active)
      const shades = () => menuPanel.contentItem.children.filter(child => child instanceof RectangularShadow)
      tryVerify(() => shades().length === 1 && shades()[0].width > 0)
      const shade = shades()[0]
      verify(!shade.contains(Qt.point(shade.width / 2, shade.height / 2)))
      const list = test.findList(menuPanel.contentItem)
      tryVerify(() => list?.count === 120 && list.height > 0)
      function step(delta, modifiers = Qt.NoModifier) {
        const previous = list.contentY
        mouseWheel(list, 50, 100, 0, delta, Qt.NoButton, modifiers)
        return list.contentY - previous
      }

      const first = step(-120)
      verify(first > 0)
      wait(170)
      compare(step(-120), first)
      const second = step(-120)
      const third = step(-120)
      verify(second > first && third > second)
      verify(step(-120) <= first * 2.2 + 1)
      compare(step(120), -first)
      compare(step(120, Qt.ControlModifier), -first)
      compare(step(120), -first)
      api.sessionLocked = true
      compare(step(-120), first)
      compare(step(-120), first)
      api.sessionLocked = false
      compare(step(-120), first)
      verify(step(-120) > first)
      keyClick(Qt.Key_Escape)
      tryVerify(() => !menu.opened)
      console.log("Desplazamiento del menú verificado")
    }
  }
}
