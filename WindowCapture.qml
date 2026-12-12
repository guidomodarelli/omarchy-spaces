import QtQuick
import Quickshell.Wayland

// Al interrumpir el zoom, Hyprland puede cambiar el tamaño de la ventana
// entre la oferta del búfer y la copia. Volver a enlazar el origen crea
// un contexto nuevo. Destruir la miniatura cancela también sus reintentos.
ScreencopyView {
  id: capture
  required property QtObject windowHandle
  readonly property int retryInterval: 100
  readonly property int maxRetries: 3
  property int retries: 0
  live: false

  onWindowHandleChanged: {
    retries = 0
    captureSource = windowHandle
  }

  Timer {
    interval: capture.retryInterval * (capture.retries + 1)
    running: !!capture.windowHandle && !capture.hasContent && capture.retries < capture.maxRetries
    repeat: true
    onTriggered: {
      capture.retries++
      capture.captureSource = null
      capture.captureSource = capture.windowHandle
    }
  }
}
