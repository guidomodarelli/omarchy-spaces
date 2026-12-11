.pragma library

// Lugar de la tira de workspace-swipe.qml al que va un atajo repetido mientras
// la tira se desliza. Es lógica pura, aparte del QML, para poder probarla con
// node (tests/).

/**
 * Elige el lugar de la tira para un destino nuevo que llega con la tira en
 * movimiento, cuidando que los escritorios queden en orden, como en la Mac.
 *
 * - Si el destino ya está en la tira (también la captura, en el lugar 0), la
 *   tira vuelve a ese lugar.
 * - Si no, la tira sigue hacia el lado del destino y pasa de largo los
 *   escritorios que quedan en el camino: yendo del 2 al 1, un 3 se pone a la
 *   derecha del 2 y no encima de la captura.
 * - Un lugar con un escritorio que no está en el camino se reemplaza, salvo la
 *   captura (lugar 0), que no se puede cambiar y se saltea.
 *
 * @param {(position: number) => number} workspaceAt Escritorio de cada lugar
 *   (0 si está vacío); el lugar 0 es la captura.
 * @param {number[]} positions Lugares ocupados de la tira, incluido el 0.
 * @param {number} targetIndex Lugar hacia el que va la tira ahora.
 * @param {number} committedId Escritorio de ese lugar.
 * @param {number} destinationId Escritorio nuevo.
 * @returns {{ index: number, place: boolean }} El lugar de destino y si hay
 *   que poner ahí el escritorio (false si ya estaba).
 */
function extendTarget(workspaceAt, positions, targetIndex, committedId, destinationId) {
  let existing = null
  for (const position of positions) {
    if (workspaceAt(position) !== destinationId) continue
    if (existing === null || Math.abs(position - targetIndex) < Math.abs(existing - targetIndex)) existing = position
  }
  if (existing !== null) return { index: existing, place: false }

  const direction = destinationId > committedId ? 1 : -1
  const onTheWay = workspaceId => (workspaceId - committedId) * direction > 0 && (destinationId - workspaceId) * direction > 0
  let index = targetIndex + direction
  for (;;) {
    const occupant = workspaceAt(index)
    if (!occupant) return { index: index, place: true }
    if (index !== 0 && !onTheWay(occupant)) return { index: index, place: true }
    index += direction
  }
}
