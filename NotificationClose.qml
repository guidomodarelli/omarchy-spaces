import QtQuick
import qs.Commons as Commons

// Conservar el MouseArea de Omarchy y el espacio compartido con la hora.
// Identificar el control por su estructura para ignorar una ✕ en el mensaje.
Item {
  id: control
  required property Item toast
  property Item mark: null
  readonly property Item button: mark?.parent ?? null
  function findMark(item) {
    if (!item) return null
    if ("hot" in item && item.children.some(child => child instanceof MouseArea)) {
      const glyph = item.children.find(child => child instanceof Text && child.text === "✕")
      if (glyph) return glyph
    }
    for (const child of item.children) {
      const result = findMark(child)
      if (result) return result
    }
    return null
  }
  onToastChanged: mark = findMark(toast)
  Binding { target: control.mark; property: "font.pixelSize"; value: Commons.Style.space(26) }
  Binding { target: control.button; property: "implicitWidth"; value: Commons.Style.space(34) }
  // La altura de la zona de clic no debe separar el título del cuerpo.
  Binding { target: control.button; property: "implicitHeight"; value: Commons.Style.space(20) }
  Binding { target: control.button; property: "height"; value: Commons.Style.space(30) }
}
