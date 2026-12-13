.pragma library

// Place of each window in the window picker grid (Overview.qml). It is
// pure logic, kept apart from the QML so it can be tested with node (tests/).
// The QML computes each slot here and animates every card toward its own,
// instead of using a Qt Grid: this way, when a window leaves (dragged to another
// desktop), the others rearrange with a single animation per card.

/**
 * Order of the windows in the grid, like Exposé in Apple's patents: by the
 * height of their center on screen, then from left to right, so the ones above
 * go in the first rows. Equal positions keep the list order.
 *
 * @param {{ x: number, y: number, width: number, height: number }[]} boxes
 * @param {number} columns Windows per row.
 * @returns {number[][]} Indexes of the windows of each row, from left to right.
 */
function gridRows(boxes, columns) {
  const centerX = index => boxes[index].x + boxes[index].width / 2
  const centerY = index => boxes[index].y + boxes[index].height / 2
  const byHeight = boxes.map((box, index) => index)
    .sort((first, second) => centerY(first) - centerY(second) || centerX(first) - centerX(second) || first - second)
  const rows = []
  for (let start = 0; start < byHeight.length; start += columns) {
    rows.push(byHeight.slice(start, start + columns)
      .sort((first, second) => centerX(first) - centerX(second) || first - second))
  }
  return rows
}

/**
 * Size of one cell of the grid, without the title below the window.
 *
 * @param {number} columns
 * @param {number} rowCount
 * @param {{ width: number, height: number, gap: number, labelHeight: number }} space
 */
function cellSize(columns, rowCount, space) {
  return {
    width: Math.max(1, (space.width - (columns - 1) * space.gap) / columns),
    height: Math.max(1, (space.height - rowCount * space.labelHeight - (rowCount - 1) * space.gap) / rowCount)
  }
}

/**
 * Scale that fits a window in a cell. A small window may grow to fill it (in a
 * dwindle spiral the last ones are a few pixels wide), but no window ends up
 * larger than the largest one of the desktop shrunk to maximumScale, so a
 * single window still looks shrunk.
 *
 * @param {{ width: number, height: number }} box Real size of the window.
 * @param {{ width: number, height: number }} cell
 * @param {{ width: number, height: number }} limit Largest size on screen.
 */
function scaleInCell(box, cell, limit) {
  return Math.min(cell.width / box.width, cell.height / box.height, limit.width / box.width, limit.height / box.height)
}

/**
 * Mission Control layout, like the Exposé grid in Apple's patents: the windows
 * go in rows and columns ordered by where they are on screen (gridRows), and
 * each one takes the largest size that fits its cell, keeping its
 * proportions (see scaleInCell). Among every possible number of columns it picks the one that
 * leaves the windows the largest total area, so the grid fills the free area
 * instead of following the shape of the tiling (a dwindle spiral would leave
 * them on a diagonal). Each row is as tall as its tallest window, an
 * incomplete last row is centered and the group is centered in the area.
 *
 * @param {{ x?: number, y?: number, width: number, height: number }[]} sizes
 *   Real place and size of each window (logical pixels, relative to the
 *   screen); without a place it counts as being at the top left corner.
 * @param {{ width: number, height: number, gap: number, labelHeight: number,
 *   maximumScale: number }} space Free area, space between windows, height of
 *   the title below each window and largest scale.
 * @returns {{ x: number, y: number, width: number, height: number }[]} For each
 *   window, its place relative to the free area, without the title; empty with
 *   no windows.
 */
function exposeLayout(sizes, space) {
  if (!sizes.length) return []
  const boxes = sizes.map(size => ({
    x: Number.isFinite(size.x) ? size.x : 0,
    y: Number.isFinite(size.y) ? size.y : 0,
    width: Math.max(1, size.width || 1),
    height: Math.max(1, size.height || 1)
  }))
  const limit = {
    width: Math.max(...boxes.map(box => box.width)) * space.maximumScale,
    height: Math.max(...boxes.map(box => box.height)) * space.maximumScale
  }
  let best = null
  for (let columns = 1; columns <= boxes.length; columns++) {
    const rowCount = Math.ceil(boxes.length / columns)
    // More columns than the last row needs only shrinks the cells.
    if (columns > 1 && Math.ceil(boxes.length / (columns - 1)) === rowCount) continue
    const cell = cellSize(columns, rowCount, space)
    const area = boxes.reduce((total, box) => total + box.width * box.height * scaleInCell(box, cell, limit) ** 2, 0)
    if (!best || area > best.area) best = { columns, rowCount, cell, area }
  }
  const rows = gridRows(boxes, best.columns)
  const places = new Array(boxes.length)
  const rowHeights = rows.map(row => Math.max(...row.map(index => boxes[index].height * scaleInCell(boxes[index], best.cell, limit))))
  const totalHeight = rowHeights.reduce((total, height) => total + height + space.labelHeight, 0) + (rows.length - 1) * space.gap
  let top = Math.max(0, (space.height - totalHeight) / 2)
  rows.forEach((row, rowIndex) => {
    const rowWidth = row.length * best.cell.width + (row.length - 1) * space.gap
    const left = (space.width - rowWidth) / 2
    row.forEach((index, column) => {
      const box = boxes[index]
      const scale = scaleInCell(box, best.cell, limit)
      const width = box.width * scale
      const height = box.height * scale
      // Centered in its cell, with the windows of a row aligned at the bottom,
      // just above their titles.
      places[index] = {
        x: Math.round(left + column * (best.cell.width + space.gap) + (best.cell.width - width) / 2),
        y: Math.round(top + rowHeights[rowIndex] - height),
        width,
        height
      }
    })
    top += rowHeights[rowIndex] + space.labelHeight + space.gap
  })
  return places
}

/**
 * Place between two layouts of the same window, at a given progress: the
 * grid follows the spaces bar while it grows, frame by frame, in a straight
 * line from one layout to the other. A window below the bar at both ends stays
 * below it all the way, and none changes row midway.
 *
 * @param {{ x: number, y: number, width: number, height: number }} from Place
 *   with the bar small (progress 0).
 * @param {{ x: number, y: number, width: number, height: number }} to Place
 *   with the bar enlarged (progress 1).
 * @param {number} progress From 0 to 1; out of range it is clamped.
 * @returns {{ x: number, y: number, width: number, height: number }}
 */
function blendPlace(from, to, progress) {
  const amount = Math.max(0, Math.min(1, progress))
  const mix = (start, end) => start + (end - start) * amount
  return { x: mix(from.x, to.x), y: mix(from.y, to.y), width: mix(from.width, to.width), height: mix(from.height, to.height) }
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
