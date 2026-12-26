import QtQuick
import QtQuick.Effects
import qs.Commons as Commons

// Un solo efecto por miniatura. El color y el desplazamiento distinguen
// selección, puntero y reposo sin dibujar líneas ni animaciones propias.
RectangularShadow {
  required property bool selected
  required property bool hovered
  property bool compact: false
  enabled: false
  containmentMask: QtObject { function contains(point: point): bool { return false } }
  blur: compact ? 18 : 28
  spread: selected ? 3 : 0
  offset: Qt.vector2d(0, selected ? 0 : 4)
  color: selected ? Qt.alpha(Qt.lighter(Commons.Color.accent, 1.2), 0.86)
                  : hovered ? Qt.alpha(Commons.Color.foreground, 0.58) : "#88000000"
}
