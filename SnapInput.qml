import QtQuick

// El selector puede recibir el clic por la capa de Qt o por el observador de
// Hyprland. Solo el segundo deja iniciar un arrastre fuera de la capa.
FocusScope {
  id: input
  required property Item picker
  required property string mode
  signal dismissed()
  signal navigate(var event)

  function releasedOutside(x, y) {
    if (mode !== "picker") return
    const local = picker.mapFromItem(input, x, y)
    if (!picker.contains(local)) dismissed()
  }

  focus: true
  Keys.onPressed: event => {
    if (event.key === Qt.Key_Escape) {
      dismissed()
      event.accepted = true
    } else if (event.key === Qt.Key_Super_L || event.key === Qt.Key_Super_R || event.key === Qt.Key_Meta) {
      // Super + arrastre desde el interior de la ventana conserva el selector.
      if (mode === "assist") dismissed()
    } else navigate(event)
  }
  MouseArea {
    anchors.fill: parent
    onClicked: input.dismissed()
  }
}
