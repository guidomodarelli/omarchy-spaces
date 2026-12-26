import QtQuick
import QtTest
import Quickshell
import qs.Ui
import qs.Commons as Commons
import "Plugin" as Plugin

ShellRoot {
  Plugin.Spaces { id: service }
  PluginBarApi {
    id: api
    moduleName: "gmodarelli.spaces"
    pluginId: moduleName
    barSize: 30
    position: "top"
    fontFamily: "monospace"
  }
  PanelWindow {
    id: panel
    anchors { top: true; left: true; right: true }
    implicitHeight: api.barSize
    Item { id: anchor; width: 80; height: panel.height }
    Commons.Translations { id: translations; directory: Qt.resolvedUrl("Plugin/i18n") }
    Plugin.StartMenu {
      id: menu
      spaces: service
      anchorItem: anchor
      bar: api
      family: true
      strings: translations
      favorites: []
      TestCase {
        name: "Inicio"
        when: panel.visible

        function test_cambioDeEscritorio() {
          const slide = service.children.find(child => child instanceof Plugin.Slide)
          slide.active = true
          slide.committedId = 2
          menu.show("apps")
          verify(menu.open && !slide.active)
          menu.workspaceChanged(2)
          tryVerify(() => menu.focusTarget.activeFocus)
          menu.workspaceChanged(3)
          tryVerify(() => !menu.open && !menu.visible)
          menu.show("apps")
          menu.workspaceChanged(2)
          verify(!menu.open)
          const overview = service.children.find(child => child instanceof Plugin.Overview)
          overview.open(false)
          overview.reveal = 1
          overview.beginSwitch(1, 2, 3)
          menu.show("options")
          menu.workspaceChanged(3)
          verify(menu.open && !overview.opened)
          tryVerify(() => menu.focusTarget.activeFocus)
          menu.workspaceChanged(2)
          tryVerify(() => !menu.open && !menu.visible)
          overview.open(false)
          overview.closing = true
          overview.beginSwitch(2, 3, 4)
          menu.show("session")
          menu.workspaceChanged(4)
          verify(menu.open && !overview.opened)
          menu.close()
          tryVerify(() => !menu.visible)
          // Abrir Inicio antes del primer intento de navegación (25 ms).
          overview.open(false)
          overview.goToSpace(5)
          menu.show("apps")
          compare(menu.pendingWorkspace, 5)
          menu.workspaceChanged(5)
          wait(100)
          verify(menu.open && !overview.opened && menu.focusTarget.activeFocus)
          menu.close()
          tryVerify(() => !menu.visible)
          console.log("Cambios de escritorio verificados")
        }

        function test_interrumpirVistas() {
          const overview = service.children.find(child => child instanceof Plugin.Overview)
          const snap = service.children.find(child => child instanceof Plugin.SnapSession)
          menu.show("options")
          tryVerify(() => menu.focusTarget.activeFocus)
          overview.open(true)
          verify(!menu.open && overview.opened)
          menu.show("session")
          verify(menu.open && !service.overlayActive)
          snap.targetScreen = Quickshell.screens[0]
          snap.openPicker()
          verify(!menu.open && snap.active)
          menu.show("apps")
          verify(menu.open && !service.overlayActive)
          tryVerify(() => menu.focusTarget.activeFocus && menu.focusPrimed)
          wait(450)
          verify(menu.open && !service.overlayActive && menu.focusTarget.activeFocus)
          api.sessionLocked = true
          verify(!menu.open)
          menu.show("session")
          verify(!menu.open)
          api.sessionLocked = false
          tryVerify(() => !menu.visible)
          console.log("Interrupciones de Inicio verificadas")
        }

        function test_cierreTrasDesplazar() {
          menu.show("apps")
          tryVerify(() => menu.focusTarget.activeFocus && menu.apps.length === 73)
          const list = menu.focusTarget.parent.children.find(item => item instanceof ListView)
          tryVerify(() => list.count === 73 && list.currentItem && list.currentItem.height > 0)
          const firstHeight = list.currentItem.height
          let changedHeight = false
          function measure() { changedHeight = true }
          list.currentItem.heightChanged.connect(measure)
          // Al salir la primera categoría de la zona precargada la lista
          // recalcula la posición del elemento seleccionado, aún el primero.
          for (let i = 0; i < 48; i++) {
            mouseWheel(list, 100, 32, 0, -120)
            wait(40)
          }
          verify(list.contentY > list.height)
          list.currentItem.heightChanged.disconnect(measure)
          verify(!changedHeight, "La primera fila cambió de altura durante el desplazamiento")
          compare(list.currentItem.height, firstHeight)
          keyClick(Qt.Key_Escape)
          tryVerify(() => !menu.open && !menu.visible)
          menu.show("apps")
          tryVerify(() => menu.focusTarget.activeFocus && menu.focusPrimed)
          mouseClick(menu.focusTarget, menu.contentWidth + 40, 0)
          tryVerify(() => !menu.open && !menu.visible)
          console.log("Cierre de Inicio verificado")
        }
      }
    }
  }
}
