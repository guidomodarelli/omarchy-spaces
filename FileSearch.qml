pragma ComponentBehavior: Bound
import QtQuick
import QtCore
import Quickshell.Io

// Una sola consulta en vuelo. Destruir el proceso al editar o cerrar también
// invalida su respuesta, incluso si se vuelve a escribir el mismo término.
Item {
  id: root
  required property string script
  required property string query
  property var matches: []
  property bool failed: false
  readonly property bool busy: delay.running || deadline.running
  visible: false

  onQueryChanged: {
    delay.stop()
    deadline.stop()
    worker.active = false
    matches = []
    failed = false
    if (query.length >= 2) delay.restart()
  }

  Timer {
    id: delay
    interval: 180
    onTriggered: {
      deadline.restart()
      worker.active = true
    }
  }

  function fail(reason) {
    deadline.stop()
    failed = true
    console.warn("Spaces FileSearch: no se completó la búsqueda local", reason)
    worker.active = false
  }

  Timer {
    id: deadline
    interval: 1800
    onTriggered: root.fail("tiempo agotado")
  }
  Loader {
    id: worker
    active: false
    sourceComponent: Component {
      Process {
        id: job
        command: ["python3", root.script]
        running: true
        stdinEnabled: true
        stdout: StdioCollector { id: response; waitForEnd: true }
        onStarted: {
          if (worker.item !== job) return
          const locations = [StandardPaths.DocumentsLocation, StandardPaths.DownloadLocation,
            StandardPaths.DesktopLocation, StandardPaths.PicturesLocation,
            StandardPaths.MusicLocation, StandardPaths.MoviesLocation]
          write(JSON.stringify({ query: root.query,
            locations: locations.map(location => String(StandardPaths.writableLocation(location))) }) + "\n")
          stdinEnabled = false
        }
        onExited: code => {
          if (worker.item !== job) return
          deadline.stop()
          if (code !== 0) { root.fail("search_files.py, código " + code); return }
          try {
            const files = JSON.parse(response.text)
            if (!Array.isArray(files)) { root.fail("formato inesperado"); return }
            root.matches = files
          } catch (error) {
            root.fail("JSON inválido")
          }
        }
      }
    }
  }
}
