import QtQuick
import Quickshell
import Quickshell.Io
import "Store" as Spaces

ShellRoot {
  Spaces.SnapLayouts { id: layouts }
  IpcHandler {
    target: "storage"

    function status(): string {
      return JSON.stringify({ ready: layouts.ready, issue: layouts.issue, writing: layouts.writing, saved: layouts.saved })
    }

    function save(): void {
      layouts.update(layouts.saved.length ? 0 : -1, { name: "Trabajo",
        zones: [{ x: 0, y: 0, width: 60, height: 120 }, { x: 60, y: 0, width: 60, height: 120 }] })
    }

    function retry(): void { layouts.retry() }
  }
}
