.pragma library

// Lugar de cada tarjeta en la grilla del selector de ventanas
// (workspace-overview.qml). Es lógica pura, aparte del QML, para poder
// probarla con node (tests/).
// El QML calcula cada lugar acá y anima cada tarjeta hacia el suyo, en lugar de
// usar un Grid de Qt: así una ventana que sale (arrastrada a otro escritorio)
// deja que las demás se reacomoden con una sola animación por tarjeta.

// Diferencia de ancho, en píxeles, que se considera un empate.
var tieTolerance = 0.5

/**
 * Columnas y tamaño de tarjeta que dejan las tarjetas más grandes en el espacio
 * libre, sin pasar de maximumCardWidth. Si varias dan el mismo tamaño (por
 * ejemplo, porque llegan al máximo), gana la de menos filas: dos ventanas van
 * lado a lado, como en la Mac, y no una debajo de la otra. Con las mismas filas
 * se queda la de menos columnas, más pareja (cuatro van de a dos).
 *
 * @param {number} count Tarjetas a ubicar.
 * @param {{ availableWidth: number, availableHeight: number, gap: number,
 *   labelHeight: number, maximumCardWidth: number, screenWidth: number,
 *   screenHeight: number }} space
 * @returns {{ columns: number, width: number, height: number }}
 */
function gridSize(count, space) {
  const cards = Math.max(1, count)
  let best = { columns: 1, rows: cards, width: 0 }
  for (let columns = 1; columns <= cards; columns++) {
    const rows = Math.ceil(cards / columns)
    const byWidth = (space.availableWidth - (columns - 1) * space.gap) / columns
    const byHeight = ((space.availableHeight - (rows - 1) * space.gap) / rows - space.labelHeight)
      * space.screenWidth / space.screenHeight
    const width = Math.min(byWidth, byHeight, space.maximumCardWidth)
    const larger = width > best.width + tieTolerance
    const tiedWithFewerRows = Math.abs(width - best.width) <= tieTolerance && rows < best.rows
    if (larger || tiedWithFewerRows) best = { columns: columns, rows: rows, width: width }
  }
  const width = Math.max(1, best.width)
  return { columns: best.columns, width: width, height: width * space.screenHeight / space.screenWidth }
}

/**
 * Lugar de la tarjeta position (0 a count - 1): las filas centradas, también
 * la última aunque tenga menos tarjetas, y el bloque centrado en el alto libre.
 *
 * @param {number} position Lugar de la tarjeta entre las que se ubican.
 * @param {number} count Tarjetas que se ubican.
 * @param {{ columns: number, width: number, height: number }} size De gridSize.
 * @param {{ panelWidth: number, top: number, availableHeight: number, gap: number,
 *   labelHeight: number }} area
 * @returns {{ x: number, y: number, width: number, height: number }} La tarjeta
 *   entera (miniatura y título); height incluye el título.
 */
function cardSlot(position, count, size, area) {
  const columns = Math.max(1, size.columns)
  const rows = Math.max(1, Math.ceil(count / columns))
  const cardHeight = size.height + area.labelHeight
  const blockHeight = rows * cardHeight + (rows - 1) * area.gap
  const top = area.top + Math.max(0, (area.availableHeight - blockHeight) / 2)
  const row = Math.floor(position / columns)
  const column = position % columns
  const inRow = Math.min(columns, count - row * columns)
  const rowWidth = inRow * size.width + (inRow - 1) * area.gap
  const left = (area.panelWidth - rowWidth) / 2
  return {
    x: Math.round(left + column * (size.width + area.gap)),
    y: Math.round(top + row * (cardHeight + area.gap)),
    width: size.width,
    height: cardHeight,
  }
}

/**
 * Lugar de cada ventana en la grilla, sin las que están afuera (la que se
 * arrastra o la que se soltó en otro escritorio): las demás ocupan su espacio.
 *
 * @param {any[]} windows Ventanas del escritorio, en orden.
 * @param {any[]} excluded Ventanas que no ocupan lugar.
 * @returns {number[]} Para cada ventana, su lugar entre las ubicadas, o -1.
 */
function slotPositions(windows, excluded) {
  let next = 0
  return windows.map(window => excluded.includes(window) ? -1 : next++)
}

/**
 * Hacia dónde se desvanece la tarjeta de una ventana que sale de la grilla:
 * hacia donde se cierra el hueco que deja.
 *
 * @param {number} index Lugar de la ventana entre las del escritorio.
 * @param {number} count Ventanas del escritorio.
 * @returns {number} 1 (derecha) la primera, -1 (izquierda) la última y 0
 *   (hacia adentro) una del medio o la única.
 */
function exitDirection(index, count) {
  if (count <= 1) return 0
  if (index === 0) return 1
  if (index === count - 1) return -1
  return 0
}
