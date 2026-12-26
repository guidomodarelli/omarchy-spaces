import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

// Una sola instancia para todos los monitores. Preparar fuera del hilo de
// dibujo y mantener el desplazamiento nativo si falta la herramienta de Qt.
Loader {
  id: service
  required property var shell
  required property string pluginDirectory
  readonly property string cache: Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache"
  source: Commons.Util.fileUrl(cache + "/omarchy-spaces/scroll/Enable.qml")
  active: build.ready
  onLoaded: item.enabled = Qt.binding(() => !!service.shell && !service.shell.sessionLocked)

  PanelShadows { observer: service.item?.enabled ? service.item.panels ?? null : null }

  Process {
    id: build
    property bool ready: false
    command: service.pluginDirectory ? ["bash", service.pluginDirectory + "/extras/scroll/build.sh"] : []
    running: !!service.shell && command.length > 0
    onExited: (code, status) => {
      ready = code === 0 && status === 0
      if (!ready) console.warn("Spaces.scroll operación=compilar dependencia=Qt6Quick código=" + code
                               + " estado=" + status + " Se conserva el desplazamiento nativo.")
    }
  }
}
