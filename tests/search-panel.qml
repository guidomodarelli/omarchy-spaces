import QtQuick
import QtTest
import Quickshell
import Quickshell.Wayland
import qs.Ui
import qs.Commons as Commons
import "Plugin" as Plugin

ShellRoot {
  Plugin.Spaces { id: service }
  PanelWindow {
    id: other
    visible: false
    implicitWidth: 100
    implicitHeight: 50
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
  }
  PluginBarApi {
    id: api
    moduleName: "gmodarelli.spaces"
    pluginId: moduleName
    barSize: 30
    position: "top"
  }
  PanelWindow {
    id: barWindow
    anchors { top: true; left: true; right: true }
    implicitHeight: api.barSize
    Item { id: anchor; width: 30; height: barWindow.height }
    Plugin.BarTools { id: tools; bar: api; anchors.right: parent.right }
    Commons.Translations { id: labels; directory: Qt.resolvedUrl("Plugin/i18n") }
    Plugin.SearchPanel {
      id: search
      spaces: service
      anchorItem: anchor
      bar: api
      strings: labels
      TestCase {
        name: "Buscar"
        when: barWindow.visible
        function test_buscar() {
          tryVerify(() => Commons.Border.isNone(search.borderSpec))
          verify(Math.abs(Commons.Color.popups.background.a - 0.95) < 0.005)
          for (const surface of ["menu", "notifications", "tooltip", "polkit"]) {
            verify(Commons.Border.isNone(Commons.Border.surfaceSpec(surface, "border", "white", 2)))
          }
          verify(!Commons.Border.isNone(Commons.Border.surfaceSpec("polkit", "border-error", "red", 0)))
          compare(Commons.Style.normalBorderWidth, 0)
          verify(!Commons.Border.isNone(Commons.Border.controlSpec("hover-cursor", "white", "blue")))
          verify(Commons.Style.focusFillAlpha > Commons.Style.normalFillAlpha)
          search.toggle()
          tryVerify(() => search.focusTarget?.activeFocus && search.focusPrimed)
          const field = search.focusTarget
          const content = search.loadedContent
          const collapsedHeight = search.contentHeight
          compare(content.results.length, 0)
          compare(search.cardOrigin.x, Math.round((search.screenW - search.contentWidth) / 2))
          field.text = "App"
          tryVerify(() => content.results.length > 7 && search.contentHeight > collapsedHeight)
          for (let i = 0; i < 9; i++) keyClick(Qt.Key_Down)
          compare(content.selection, 9)
          keyClick(Qt.Key_Up)
          compare(content.selection, 8)
          field.text = "calculos"
          tryVerify(() => content.results.some(result => result.name === "Cálculos de enero.ods"))
          compare(content.selection, 0)
          field.text = "2024-01-15"
          tryVerify(() => content.results[0]?.name === "2024-01-15 informe.pdf")
          field.text = "2+4"
          tryVerify(() => content.results.some(result => result.name === "2+4.txt"))
          compare(content.results[0].name, "6")
          field.text = "texto"
          tryVerify(() => content.results.some(result => result.name === "<b>texto.txt"))
          field.text = "enero"
          field.text = "sincoincidencias"
          wait(380)
          compare(content.results.length, 0)
          compare(field.text, "sincoincidencias")
          field.text = "enero"
          keyClick(Qt.Key_Escape)
          verify(!search.open)
          search.toggle()
          tryVerify(() => field.activeFocus && search.focusPrimed)
          wait(400)
          compare(content.results.length, 0)
          compare(field.text, "")
          compare(search.contentHeight, collapsedHeight)
          verify(search.open && field.activeFocus)
          mouseClick(field, -120, 0)
          tryVerify(() => !search.open && !search.visible)
          console.log("Búsqueda y reapertura verificadas")
        }

        function test_centradoHorizontal() {
          const panel = tools.data.find(item => item instanceof Plugin.SearchPanel)
          const button = tools.children.find(item => item.Accessible.name === labels.t("search.title"))
          verify(panel && button)
          mouseClick(button)
          tryVerify(() => panel.focusTarget?.activeFocus && panel.focusPrimed)
          const field = panel.focusTarget
          const center = panel.screenW / 2
          const top = Math.round(panel.screenH * 0.26)
          function verifyPosition() {
            compare(panel.cardOrigin.y, top)
            fuzzyCompare(panel.cardOrigin.x + panel.growOrigin.x, center, 0.5)
            fuzzyCompare(field.mapToItem(null, field.width / 2, 0).x, center, 0.5)
          }
          verifyPosition()
          field.text = "App"
          tryVerify(() => panel.loadedContent.results.length > 7)
          tryCompare(panel, "drawnHeight", panel.contentHeight)
          verifyPosition()
          keyClick(Qt.Key_Escape)
          tryVerify(() => !panel.visible)
          console.log("Centrado horizontal verificado")
        }

        function test_focoDeLaUltimaApertura() {
          search.toggle()
          tryVerify(() => search.focusPrimed && search.focusTarget.activeFocus)
          for (let i = 0; i < 5; i++) {
            search.toggle()
            search.toggle()
            tryVerify(() => search.focusPrimed && search.focusTarget.activeFocus)
            verify(search.open)
          }
          // Una pérdida real del teclado tras reabrir sí debe cerrar Buscar.
          other.visible = true
          tryVerify(() => !search.open && !search.visible)
          other.visible = false
          console.log("Cesión del teclado verificada")
        }

        function test_interrupciones() {
          for (const reduced of [true, false]) {
            Commons.Style.reduceMotion = reduced
            search.toggle()
            tryVerify(() => search.focusTarget?.activeFocus)
            search.focusTarget.text = "2+3*4"
            compare(search.loadedContent.results[0].name, "14")
            keyClick(Qt.Key_Return)
            tryVerify(() => !search.open)
            search.toggle()
            search.workspaceChanged(4)
            verify(!search.open)
            search.toggle()
            const overview = service.children.find(child => child instanceof Plugin.Overview)
            overview.open(true)
            verify(!search.open)
            search.toggle()
            verify(search.open && !service.overlayActive)
            api.sessionLocked = true
            verify(!search.open)
            search.toggle()
            verify(!search.open)
            api.sessionLocked = false
            tryVerify(() => !search.visible)
          }
          console.log("Interrupciones de Buscar verificadas")
        }
      }
    }
  }
}
