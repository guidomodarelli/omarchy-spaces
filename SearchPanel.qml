pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons as Commons
import "lib/spaces.js" as Spaces

DesktopPanel {
  id: searchPanel
  centerOnBar: true
  gap: barPos === "top" ? Math.max(margin, Math.round(screenH * 0.26) - barThickness) : margin
  padding: Commons.Style.space(10)
  contentWidth: fittedContentWidth(Commons.Style.space(660))
  contentHeight: fittedContentHeight(loadedContentHeight)
  focusTarget: loadedContent?.field ?? null
  content: SearchContent { panel: searchPanel }

  function toggle() {
    if (open) { close(); return }
    if (!prepare()) return
    ensureContent().reset()
    open = true
  }

  function activate(result) {
    if (!open || !result) return
    if (result.kind === "app") launch(result.entry)
    else if (result.key) runAction(result.key)
    else if (result.kind === "window") {
      const address = Spaces.windowAddress(result.address)
      if (!address) return
      close()
      Hyprland.dispatch('hl.dsp.focus({ window = "address:' + address + '" })')
    } else if (result.kind === "calculation") {
      Quickshell.clipboardText = result.name
      close()
    } else if (result.url) {
      if (Qt.openUrlExternally(result.url)) close()
      else {
        console.warn("Spaces SearchPanel: no se pudo abrir el resultado local", result.kind)
        loadedContent.openFailed = true
      }
    }
  }
}
