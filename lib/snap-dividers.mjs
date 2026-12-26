import { minSpan, shiftBoundary, units } from "./snap-layouts.mjs"

// Dos bordes que coinciden solo en una esquina son independientes. Si una
// ventana abarca varios tramos (una T), todos ellos deben moverse juntos.
function neighbours(panes, axis) {
  const size = axis === "x" ? "width" : "height"
  const cross = axis === "x" ? "y" : "x"
  const span = axis === "x" ? "height" : "width"
  const pairs = []
  panes.forEach((first, left) => {
    panes.forEach((second, right) => {
      const boundary = first[axis] + first[size]
      if (boundary !== second[axis]) return
      const start = Math.max(first[cross], second[cross])
      const end = Math.min(first[cross] + first[span], second[cross] + second[span])
      if (end > start) pairs.push({ left, right, boundary, start, end })
    })
  })
  return pairs
}

/**
 * Encuentra los separadores accesibles entre ventanas presentes. Los huecos
 * sin ocupar siguen participando del reparto, pero nunca capturan el ratón.
 * @param {object} group Grupo con rectángulos locales en píxeles y miembros por índice.
 * @returns {Array} Tramos con su eje, posición y zonas vinculadas.
 */
export function dividersFor(group) {
  if (!group) return []
  const result = []
  const occupied = group.members.map(member => member.index)
  for (const axis of ["x", "y"]) {
    const pairs = neighbours(group.panes, axis)
    for (const pair of pairs) {
      if (!occupied.includes(pair.left) || !occupied.includes(pair.right)) continue
      const indices = [pair.left, pair.right]
      for (const index of indices) {
        for (const other of pairs) {
          if (other.boundary !== pair.boundary || (other.left !== index && other.right !== index)) continue
          if (!indices.includes(other.left)) indices.push(other.left)
          if (!indices.includes(other.right)) indices.push(other.right)
        }
      }
      const previous = result.find(handle => handle.axis === axis && handle.boundary === pair.boundary
        && handle.indices.includes(pair.left) && handle.start <= pair.end && handle.end >= pair.start)
      if (previous) {
        previous.start = Math.min(previous.start, pair.start)
        previous.end = Math.max(previous.end, pair.end)
      } else {
        result.push({ id: axis + pair.left + "-" + pair.right, axis, indices,
          boundary: pair.boundary, start: pair.start, end: pair.end })
      }
    }
  }
  return result
}

/**
 * El punto de partida es siempre el del botón presionado. Así se puede
 * invertir el movimiento sin acumular redondeos ni cambiar el diseño guardado.
 * @param {object} group Grupo al comenzar el arrastre.
 * @param {object} divider Separador elegido en ese instante.
 * @param {number} delta Recorrido del puntero en píxeles lógicos.
 * @returns {Array} Zonas dentro del área de trabajo.
 */
export function resizedPanes(group, divider, delta) {
  const area = group.area
  const length = divider.axis === "x" ? area.width - area.outer.left - area.outer.right
    : area.height - area.outer.top - area.outer.bottom
  const minimum = Math.max(1, Math.floor(length * minSpan / units))
  return shiftBoundary(group.panes, divider.axis, divider.boundary, divider.boundary + delta, minimum, divider.indices)
}

/** La misma franja define la captura del ratón y el solapamiento, incluso sin hover. */
export function hitBox(handle) {
  const reach = Math.min(116, Math.round((handle.end - handle.start) * 0.65))
  const origin = Math.round((handle.start + handle.end - reach) / 2)
  const thickness = 12
  const edge = handle.boundary - thickness / 2
  return handle.axis === "x"
    ? { x: edge, y: origin, width: thickness, height: reach }
    : { x: origin, y: edge, width: reach, height: thickness }
}

/** Ocultar el tirador completo si queda tapada cualquier parte de su área interactiva. */
export function covered(box, frames) {
  return frames.some(frame => box.x < frame.x + frame.width && frame.x < box.x + box.width
    && box.y < frame.y + frame.height && frame.y < box.y + box.height)
}
