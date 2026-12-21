import QtQuick
import Quickshell
import Quickshell.Io
import "lib/snap-layouts.mjs" as Layouts

// Los diseños son persistentes. Las ventanas y sus títulos pertenecen a la
// sesión actual y nunca se escriben en el archivo.
Item {
  id: root
  readonly property string directory: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy-spaces"
  property var saved: []
  property var pending: null
  property string issue: ""
  property bool ready: false
  readonly property bool writing: pending !== null
  signal committed(int index)

  function load(text) {
    let layouts = null
    try {
      layouts = Layouts.readLayouts(JSON.parse(text))
    } catch (error) {
      // El mismo aviso cubre tanto un JSON truncado como una versión desconocida.
      layouts = null
    }
    ready = !!layouts
    if (layouts) {
      saved = layouts
      issue = ""
    } else {
      console.warn("Spaces.layouts operación=leer motivo=formato_inválido acción=conservar_archivo")
      issue = "snap.readError"
    }
  }

  function update(index, value) {
    if (!ready || writing) return
    const layouts = saved.slice()
    if (index < 0) {
      index = layouts.length
      layouts.push(value)
    } else if (value) layouts[index] = value
    else layouts.splice(index, 1)
    const document = { version: 1, layouts }
    if (!Layouts.readLayouts(document)) {
      issue = "snap.invalid"
      return
    }
    issue = ""
    pending = { layouts, index: value ? index : -1, text: JSON.stringify(document) + "\n" }
  }

  function retry() {
    if (!writing) file.reload()
  }

  FileView {
    id: file
    path: root.directory + "/snap-layouts.json"
    printErrors: false
    onLoaded: root.load(text())
    onLoadFailed: error => {
      if (error === FileViewError.FileNotFound) {
        root.saved = []
        root.ready = true
        root.issue = ""
        return
      }
      root.ready = false
      root.issue = "snap.readError"
      console.warn("Spaces.layouts operación=leer dependencia=FileView código=" + error)
    }
  }

  // FileView recuerda el último texto enviado incluso si falló la escritura.
  // Cada intento tiene su propia instancia para poder reintentar sin cambiar
  // el borrador y recibir la confirmación también al guardar sin cambios.
  Loader {
    active: root.writing
    onLoaded: item.setText(root.pending.text)
    sourceComponent: FileView {
      path: file.path
      atomicWrites: true
      preload: false
      printErrors: false
      onSaved: {
        const result = root.pending
        root.saved = result.layouts
        root.pending = null
        root.committed(result.index)
      }
      onSaveFailed: error => {
        root.issue = "snap.writeError"
        root.pending = null
        console.warn("Spaces.layouts operación=guardar dependencia=FileView código=" + error)
      }
    }
  }
}
