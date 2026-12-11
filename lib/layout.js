.pragma library

// Slot of each card in the window picker grid (workspace-overview.qml). It is
// pure logic, kept apart from the QML so it can be tested with node (tests/).
// The QML computes each slot here and animates every card toward its own,
// instead of using a Qt Grid: this way, when a window leaves (dragged to another
// desktop), the others rearrange with a single animation per card.

// Width difference, in pixels, that counts as a tie.
var tieTolerance = 0.5

/**
 * Columns and card size that make the cards as large as possible in the free
 * space, without exceeding maximumCardWidth. If several options give the same
 * size (for example, because they all reach the maximum), the one with fewer
 * rows wins: two windows go side by side, as on a Mac, rather than one below the
 * other. With the same rows, the one with fewer columns is kept, which is more
 * even (four go two by two).
 *
 * @param {number} count Cards to place.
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
 * Slot of the card at position (0 to count - 1): rows are centered, including
 * the last one even if it has fewer cards, and the block is centered in the free
 * height.
 *
 * @param {number} position Position of the card among those being placed.
 * @param {number} count Cards being placed.
 * @param {{ columns: number, width: number, height: number }} size From gridSize.
 * @param {{ panelWidth: number, top: number, availableHeight: number, gap: number,
 *   labelHeight: number }} area
 * @returns {{ x: number, y: number, width: number, height: number }} The whole
 *   card (thumbnail and title); height includes the title.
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
 * Slot of each window in the grid, leaving out those that are outside (the one
 * being dragged or the one dropped on another desktop): the others take up its
 * space.
 *
 * @param {any[]} windows Windows of the desktop, in order.
 * @param {any[]} excluded Windows that take no slot.
 * @returns {number[]} For each window, its slot among those placed, or -1.
 */
function slotPositions(windows, excluded) {
  let next = 0
  return windows.map(window => excluded.includes(window) ? -1 : next++)
}

/**
 * Direction in which the card of a window leaving the grid fades out: toward
 * where the gap it leaves closes.
 *
 * @param {number} index Position of the window among those of the desktop.
 * @param {number} count Windows of the desktop.
 * @returns {number} 1 (right) for the first, -1 (left) for the last and 0
 *   (inward) for one in the middle or the only one.
 */
function exitDirection(index, count) {
  if (count <= 1) return 0
  if (index === 0) return 1
  if (index === count - 1) return -1
  return 0
}
