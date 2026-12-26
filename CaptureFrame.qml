import QtQuick
import Quickshell.Widgets
import qs.Commons as Commons

// El halo no debe teñir una captura translúcida. Antes de recibirla,
// dejar visible la transición de la ventana que está debajo.
ClippingRectangle {
  required property bool captured
  color: captured ? Commons.Color.background : "transparent"
}
