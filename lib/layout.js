.pragma library

// Place of each window in the window picker grid (Overview.qml). It is
// pure logic, kept apart from the QML so it can be tested with node (tests/).
// The QML computes each slot here and animates every card toward its own,
// instead of using a Qt Grid: this way, when a window leaves (dragged to another
// desktop), the others rearrange with a single animation per card.

// Steps of the search for the largest common scale; 30 halvings leave an
// error far below a pixel.
var scaleSearchSteps = 30

/**
 * Rows of windows for one scale: each window, at that scale, goes in the
 * current row while it fits in the width, and otherwise starts a new one.
 *
 * @param {{ width: number, height: number }[]} sizes Real size of each window.
 * @param {number} scale Common scale.
 * @param {number} width Width available for a row.
 * @param {number} gap Space between two windows of a row.
 * @returns {number[][]} Indexes of the windows of each row.
 */
function packRows(sizes, scale, width, gap) {
  const rows = []
  let row = []
  let rowWidth = 0
  sizes.forEach((size, index) => {
    const windowWidth = size.width * scale
    if (row.length && rowWidth + gap + windowWidth > width) {
      rows.push(row)
      row = []
      rowWidth = 0
    }
    rowWidth += (row.length ? gap : 0) + windowWidth
    row.push(index)
  })
  if (row.length) rows.push(row)
  return rows
}

/** Height of a row: its tallest window at that scale plus the title. */
function rowHeight(row, sizes, scale, labelHeight) {
  return Math.max(...row.map(index => sizes[index].height * scale)) + labelHeight
}

/**
 * Mission Control layout, like on a Mac: every window on the same background,
 * shrunk by one common scale so a large window stays larger than a small one,
 * in rows centered in the free space. The scale is the largest that fits, up
 * to maximumScale, so that even a single window looks shrunk.
 *
 * @param {{ width: number, height: number }[]} sizes Real size of each window
 *   (logical pixels), in the order they are placed.
 * @param {{ width: number, height: number, gap: number, labelHeight: number,
 *   maximumScale: number }} space Free area, space between windows (also
 *   between rows), height of the title below each window and largest scale.
 * @returns {{ x: number, y: number, width: number, height: number }[]} For each
 *   window, its place relative to the free area, without the title; empty with
 *   no windows.
 */
function exposeLayout(sizes, space) {
  if (!sizes.length) return []
  const safeSizes = sizes.map(size => ({ width: Math.max(1, size.width || 1), height: Math.max(1, size.height || 1) }))
  const fits = scale => {
    if (safeSizes.some(size => size.width * scale > space.width)) return false
    const rows = packRows(safeSizes, scale, space.width, space.gap)
    const height = rows.reduce((total, row) => total + rowHeight(row, safeSizes, scale, space.labelHeight), 0)
      + (rows.length - 1) * space.gap
    return height <= space.height
  }
  let low = 0
  let high = space.maximumScale
  if (fits(high)) low = high
  else {
    for (let step = 0; step < scaleSearchSteps; step++) {
      const middle = (low + high) / 2
      if (fits(middle)) low = middle
      else high = middle
    }
  }
  const scale = low
  const rows = packRows(safeSizes, scale, space.width, space.gap)
  const heights = rows.map(row => rowHeight(row, safeSizes, scale, space.labelHeight))
  const blockHeight = heights.reduce((total, height) => total + height, 0) + (rows.length - 1) * space.gap
  const places = new Array(safeSizes.length)
  let top = Math.max(0, (space.height - blockHeight) / 2)
  rows.forEach((row, rowIndex) => {
    const rowWidth = row.reduce((total, index) => total + safeSizes[index].width * scale, 0) + (row.length - 1) * space.gap
    let left = (space.width - rowWidth) / 2
    const windowsHeight = heights[rowIndex] - space.labelHeight
    row.forEach(index => {
      const width = safeSizes[index].width * scale
      const height = safeSizes[index].height * scale
      // Windows of a row share its middle, like on a Mac.
      places[index] = { x: Math.round(left), y: Math.round(top + (windowsHeight - height) / 2), width: width, height: height }
      left += width + space.gap
    })
    top += heights[rowIndex] + space.gap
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
