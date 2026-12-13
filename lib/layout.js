.pragma library

// Place of each window in the window picker grid (Overview.qml). It is
// pure logic, kept apart from the QML so it can be tested with node (tests/).
// The QML computes each slot here and animates every card toward its own,
// instead of using a Qt Grid: this way, when a window leaves (dragged to another
// desktop), the others rearrange with a single animation per card.

// Steps of the search for the largest common scale; 20 halvings leave an
// error far below a pixel at any screen size.
var scaleSearchSteps = 20

// Least distance (real pixels) two overlapping windows are pushed apart per
// round, and the limit of rounds: enough to spread dozens of stacked windows,
// and a guard so the layout always ends.
var separationStep = 12
var separationRoundLimit = 4000
// Share of the distance that clears an overlap applied per round: the whole
// one overshoots when several windows push the same one.
var separationDamping = 0.5

/**
 * True if two boxes overlap, counting the padding around each one.
 *
 * @param {{ x: number, y: number, width: number, height: number }} first
 * @param {{ x: number, y: number, width: number, height: number }} second
 * @param {{ horizontal: number, vertical: number }} padding Space that must stay
 *   free between them, in real pixels.
 */
function boxesOverlap(first, second, padding) {
  return first.x < second.x + second.width + padding.horizontal && second.x < first.x + first.width + padding.horizontal
    && first.y < second.y + second.height + padding.vertical && second.y < first.y + first.height + padding.vertical
}

/** Smallest box that holds every box. */
function boundsOf(boxes) {
  const left = Math.min(...boxes.map(box => box.x))
  const top = Math.min(...boxes.map(box => box.y))
  const right = Math.max(...boxes.map(box => box.x + box.width))
  const bottom = Math.max(...boxes.map(box => box.y + box.height))
  return { x: left, y: top, width: right - left, height: bottom - top }
}

/**
 * Spreads the windows from where they are on screen, like Exposé on a Mac:
 * while two of them overlap (padding included) both are pushed apart along
 * the line between their centers, so a window on the left stays on the left
 * and one above stays above. When the group grows taller than the free area
 * allows, the vertical push is halved, so it spreads sideways and fills a wide
 * area instead of stacking.
 *
 * @param {{ x: number, y: number, width: number, height: number }[]} boxes
 *   Real place of each window.
 * @param {{ horizontal: number, vertical: number }} padding Space between two
 *   windows, in real pixels (the title below each one is in vertical).
 * @param {number} areaRatio Width / height of the free area.
 * @returns {{ x: number, y: number, width: number, height: number }[]} New
 *   place of each window, same size, without overlaps.
 */
function separateBoxes(boxes, padding, areaRatio) {
  const placed = boxes.map(box => ({ x: box.x, y: box.y, width: box.width, height: box.height }))
  for (let round = 0; round < separationRoundLimit; round++) {
    // Every push of a round is measured on the same places and applied at the
    // end: a window caught between others gets opposite pushes that cancel
    // out, so one centered on screen stays in the middle instead of being
    // thrown to whichever side was checked first.
    const shifts = placed.map(() => ({ x: 0, y: 0 }))
    const bounds = boundsOf(placed)
    const tooTall = bounds.width / bounds.height < areaRatio
    let moved = false
    for (let first = 0; first < placed.length; first++) {
      for (let second = first + 1; second < placed.length; second++) {
        const one = placed[first]
        const other = placed[second]
        if (!boxesOverlap(one, other, padding)) continue
        moved = true
        let horizontal = (one.x + one.width / 2) - (other.x + other.width / 2)
        let vertical = (one.y + one.height / 2) - (other.y + other.height / 2)
        // Centered one over the other (a window opened on top of another):
        // in a wide area they go side by side, earlier windows to the left,
        // instead of stacking and shrinking both.
        if (Math.abs(horizontal) < 1 && (tooTall || vertical === 0)) horizontal = -(Math.abs(vertical) + 1)
        if (tooTall) vertical /= 2
        else horizontal /= 2
        const length = Math.abs(horizontal) + Math.abs(vertical) || 1
        const directionX = horizontal / length
        const directionY = vertical / length
        // Part of the distance along that direction that clears the overlap
        // on one axis, split between both: pairs come apart in a few rounds
        // instead of creeping a few pixels at a time, without overshooting.
        const overlapX = Math.min(one.x + one.width, other.x + other.width) - Math.max(one.x, other.x) + padding.horizontal
        const overlapY = Math.min(one.y + one.height, other.y + other.height) - Math.max(one.y, other.y) + padding.vertical
        const clearing = Math.min(directionX ? overlapX / Math.abs(directionX) : Infinity, directionY ? overlapY / Math.abs(directionY) : Infinity)
        const distance = Math.max(separationStep, clearing * separationDamping) / 2
        shifts[first].x += directionX * distance
        shifts[first].y += directionY * distance
        shifts[second].x -= directionX * distance
        shifts[second].y -= directionY * distance
      }
    }
    if (!moved) break
    placed.forEach((box, index) => {
      box.x += shifts[index].x
      box.y += shifts[index].y
    })
  }
  return placed
}

/**
 * Mission Control layout, like on a Mac: every window on the same background,
 * spread from where it is on screen (separateBoxes) and shrunk by one common
 * scale, so a large window stays larger than a small one and the windows keep
 * their arrangement (left, right, above, below) instead of lining up in one
 * row. The group is centered in the free area. The scale is the largest that
 * fits, up to maximumScale, so that even a single window looks shrunk.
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
  const areaRatio = Math.max(1, space.width) / Math.max(1, space.height)
  // Spread for a given scale: the gap and the title are fixed on screen, so in
  // real pixels they grow as the scale shrinks.
  const spreadFor = scale => separateBoxes(boxes, { horizontal: space.gap / scale, vertical: (space.gap + space.labelHeight) / scale }, areaRatio)
  const fits = scale => {
    const bounds = boundsOf(spreadFor(scale))
    return bounds.width * scale <= space.width && bounds.height * scale + space.labelHeight <= space.height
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
  // An area too small for any scale still gets a (tiny) layout.
  const scale = Math.max(low, 1e-3)
  const spread = spreadFor(scale)
  const bounds = boundsOf(spread)
  const left = (space.width - bounds.width * scale) / 2
  const top = Math.max(0, (space.height - bounds.height * scale - space.labelHeight) / 2)
  return spread.map(box => ({
    x: Math.round(left + (box.x - bounds.x) * scale),
    y: Math.round(top + (box.y - bounds.y) * scale),
    width: box.width * scale,
    height: box.height * scale
  }))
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
