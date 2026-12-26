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
      TestCase {
        name: "Inicio"
        when: panel.visible

        function test_aplicacionReemplazada() {
          menu.show("start")
          tryVerify(() => menu.focusTarget.activeFocus)
          menu.focusTarget.text = "App 02"
          tryVerify(() => menu.apps.length === 1 && menu.apps[0].entry.id === "test-2")
          const directory = Quickshell.env("XDG_DATA_DIRS")
          const target = directory + "/applications/test-2.desktop"
          Quickshell.execDetached(["mv", directory + "/reemplazo.desktop", target])
          tryVerify(() => DesktopEntries.byId("test-2")?.name === "Otra")
          keyClick(Qt.Key_Return)
          tryVerify(() => menu.open && !menu.apps.length, 1500, "Hay que actualizar la lista sin ejecutar la nueva aplicación")
          Quickshell.execDetached(["mv", directory + "/original.desktop", target])
          tryVerify(() => DesktopEntries.byId("test-2")?.name === "App 02")
          menu.close()
          tryVerify(() => !menu.visible)
          console.log("Reemplazo de aplicación verificado")
        }

        function test_reabrirMientrasSeIniciaUnaAplicacion() {
          menu.show("start")
          tryVerify(() => menu.focusTarget.activeFocus)
          menu.focusTarget.text = "App 04"
          tryVerify(() => menu.apps.length === 1)
          keyClick(Qt.Key_Return)
          menu.close()
          menu.show("options")
          tryVerify(() => !menu.launcher.running && menu.focusTarget.activeFocus)
          verify(menu.open && menu.page === "options")
          menu.close()
          tryVerify(() => !menu.visible)
          console.log("Reapertura de Inicio verificada")
        }

        function test_flechasYActualizacionDeAplicaciones() {
          menu.show("start")
          tryVerify(() => menu.focusTarget.activeFocus && menu.applications.length === 73)
          menu.focusTarget.text = "App"
          const list = menu.focusTarget.parent.children.find(item => item instanceof ListView)
          tryVerify(() => list.count === 73 && list.currentItem)
          const first = list.currentItem
          mouseMove(first, 40, 16)
          keyClick(Qt.Key_Down)
          keyClick(Qt.Key_Down)
          keyClick(Qt.Key_Up)
          compare(list.currentItem.modelData.name, "App 02")

          const directory = Quickshell.env("XDG_DATA_DIRS")
          Quickshell.execDetached(["mv", directory + "/folio.desktop", directory + "/applications/folio.desktop"])
          tryVerify(() => DesktopEntries.applications.values.some(entry => entry.id === "folio"))
          compare(list.currentItem.modelData.name, "App 02")
          verify(list.currentItem.children.find(item => item instanceof Plugin.StartAction).highlighted)
          compare(first.children.find(item => item instanceof Plugin.StartAction).color.a, 0)
          for (let i = 0; i < 14; i++) keyClick(Qt.Key_Down)
          tryVerify(() => list.contentY > 0)
          verify(list.currentItem.children.find(item => item instanceof Plugin.StartAction).highlighted)
          const start = list.contentY
          mouseWheel(list, 40, 16, 0, -120)
          tryVerify(() => list.contentY > start && !list.moving)
          tryVerify(() => !list.currentItem.children.find(item => item instanceof Plugin.StartAction).highlighted)
          const hovered = list.itemAt(40, list.contentY + 16)
          tryVerify(() => hovered.children.find(item => item instanceof Plugin.StartAction).color.a > 0)
          menu.focusTarget.text = "sin coincidencias"
          keyClick(Qt.Key_Down)
          keyClick(Qt.Key_Return)
          verify(menu.open && !list.count)
          menu.focusTarget.text = "App 0"
          tryVerify(() => list.currentItem?.modelData.name === "App 01")
          keyClick(Qt.Key_Down)
          compare(list.currentItem.modelData.name, "App 02")
          keyClick(Qt.Key_Return)
          tryVerify(() => !menu.open)
          tryVerify(() => !menu.visible)

          menu.show("start")
          tryVerify(() => menu.focusTarget.activeFocus && menu.favorites.length === 1)
          compare(menu.favorites[0].id, "folio")
          const folders = menu.focusTarget.parent.children.find(item => item instanceof Flickable && item.visible)
          const shortcuts = folders.contentItem.children[0].children.find(item => item instanceof Row)
          mouseClick(shortcuts.children[0])
          tryVerify(() => !menu.open)
          tryVerify(() => !menu.visible)
          if (DesktopEntries.byId("test-3")?.runInTerminal) {
            menu.show("start")
            tryVerify(() => menu.focusTarget.activeFocus)
            menu.focusTarget.text = "App 03"
            tryVerify(() => menu.apps.length === 1)
            keyClick(Qt.Key_Return)
            tryVerify(() => !menu.open && !menu.visible)
          }
          console.log("Navegación de Inicio verificada")
        }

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
          const expected = DesktopEntries.byId("folio") ? 74 : 73
          tryVerify(() => menu.focusTarget.activeFocus && menu.apps.length === expected)
          const list = menu.focusTarget.parent.children.find(item => item instanceof ListView)
          tryVerify(() => list.count === menu.apps.length && list.currentItem && list.currentItem.height > 0)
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
