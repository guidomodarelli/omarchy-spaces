import QtQuick
import Quickshell
import Quickshell.Io
import "Plugin"

// Los gestos llegan como eventos de Hyprland, igual que en la sesión real.
ShellRoot {
  Overview { id: overview }
  Slide { }

  // Cuadro intermedio de la restauración de un grupo, sin depender del reloj.
  IpcHandler {
    target: "test"
    function restoreGroup(address: string, reveal: real): void {
      overview.departingMembers = [address, "0"]
      overview.closing = true
      overview.reveal = reveal
    }
  }
}
