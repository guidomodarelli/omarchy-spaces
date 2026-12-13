// Place of each window in the window picker grid (Overview.qml). It is
// pure logic, kept apart from the QML so it can be tested with node (tests/).
// It is an ECMAScript module so that both the QML and the WorkerScript that
// computes the layout off the main thread (layout-worker.mjs) can import it.
// The QML computes each slot here and animates every card toward its own,
// instead of using a Qt Grid: this way, when a window leaves (dragged to another
// desktop), the others rearrange with a single animation per card.

// Adjusting the scale to the spread: each pass lowers it at least this share
// (a pass that only crept down would never end), up to a limit of passes that
// reaches the smallest scale from the largest. Two or three passes are usual.
const scaleStep = 0.03
const scalePassLimit = 250
const minimumScale = 1e-3
// Real pixels by which two windows may overlap and still count as touching.
const touchTolerance = 1e-3
// Two windows count as piled up (see unstack) when their centers are closer
// than this share of the smaller one's width and height: a cascade of
// floating windows, or one opened on top of another.
const stackedReach = 0.25

/**
 * True if two boxes overlap, counting the padding around each one.
 *
 * @param {{ x: number, y: number, width: number, height: number }} first
 * @param {{ x: number, y: number, width: number, height: number }} second
 * @param {{ horizontal: number, vertical: number }} padding Space that must stay
 *   free between them, in real pixels.
 */
export function boxesOverlap(first, second, padding) {
  return first.x < second.x + second.width + padding.horizontal && second.x < first.x + first.width + padding.horizontal
    && first.y < second.y + second.height + padding.vertical && second.y < first.y + first.height + padding.vertical
}

/** Smallest box that holds every box (a plain loop: it runs every round). */
export function boundsOf(boxes) {
  let left = Infinity
  let top = Infinity
  let right = -Infinity
  let bottom = -Infinity
  for (const box of boxes) {
    left = Math.min(left, box.x)
    top = Math.min(top, box.y)
    right = Math.max(right, box.x + box.width)
    bottom = Math.max(bottom, box.y + box.height)
  }
  return { x: left, y: top, width: right - left, height: bottom - top }
}

/**
 * Ordered set of the windows the sweep line crosses, by center and then by
 * window order: inserting finds the place with a binary search.
 */
function sweepLine(center) {
  const members = []
  const before = (one, other) => center(one) < center(other) || (center(one) === center(other) && one < other)
  return {
    members,
    insert(index) {
      let low = 0
      let high = members.length
      while (low < high) {
        const middle = (low + high) >> 1
        if (before(members[middle], index)) low = middle + 1
        else high = middle
      }
      members.splice(low, 0, index)
      return low
    },
    remove(index) { members.splice(members.indexOf(index), 1) }
  }
}

/**
 * Separation constraints between neighbors, built with a sweep line
 * (Dwyer, Marriott and Stuckey, "Fast Node Overlap Removal", 2005): the line
 * runs across one axis and holds the windows it crosses, ordered on the other;
 * only windows next to each other on the line get a constraint, so there are
 * O(n) of them instead of one per pair.
 *
 * @param {object[]} boxes Windows with x, y, width and height.
 * @param {"x" | "y"} axis Axis on which the constraints separate.
 * @param {{ horizontal: number, vertical: number }} padding Space between two
 *   windows.
 * @param {(one: number, other: number) => boolean} separates For two windows
 *   that overlap, whether this axis should separate them (on the x axis, the
 *   ones the y axis would separate with less movement are left for it).
 * @returns {{ left: number, right: number, gap: number }[]} The center of
 *   right must stay at least gap after the center of left.
 */
function neighborConstraints(boxes, axis, padding, separates) {
  const across = axis === "x" ? "y" : "x"
  const size = axis === "x" ? "width" : "height"
  const acrossSize = axis === "x" ? "height" : "width"
  const gapAlong = axis === "x" ? padding.horizontal : padding.vertical
  const gapAcross = axis === "x" ? padding.vertical : padding.horizontal
  const center = index => boxes[index][axis] + boxes[index][size] / 2
  // Overlap of two windows along an axis, padding included (negative: apart).
  const overlapAlong = (one, other) => (boxes[one][size] + boxes[other][size]) / 2 + gapAlong - Math.abs(center(one) - center(other))
  const events = []
  boxes.forEach((box, index) => {
    // The padding counts on the side the line runs along too, so windows that
    // only come close without touching are kept in order as well.
    // A thousandth of a pixel less on each side: windows that touch exactly
    // (a grid from unstack) must not count as overlapping by a rounding error.
    events.push({ at: box[across] - gapAcross / 2 + touchTolerance, opens: true, index })
    events.push({ at: box[across] + box[acrossSize] + gapAcross / 2 - touchTolerance, opens: false, index })
  })
  // At the same coordinate a window closes before the next one opens: they touch, they do not overlap.
  events.sort((one, other) => one.at - other.at || (one.opens === other.opens ? one.index - other.index : one.opens ? 1 : -1))
  const line = sweepLine(center)
  const leftOf = new Map()
  const rightOf = new Map()
  const constraints = []
  const seen = new Set()
  const constrain = (left, right) => {
    const key = left + ":" + right
    if (seen.has(key)) return
    seen.add(key)
    constraints.push({ left, right, gap: (boxes[left][size] + boxes[right][size]) / 2 + gapAlong })
  }
  // Neighbors on one side of index on the line: walking outward, the windows
  // this axis should separate, up to the first one that is already apart.
  const neighbors = (position, step, index) => {
    const found = []
    for (let other = position + step; other >= 0 && other < line.members.length; other += step) {
      const member = line.members[other]
      if (overlapAlong(member, index) <= touchTolerance) { found.push(member); break }
      if (separates(member, index)) found.push(member)
    }
    return found
  }
  for (const event of events) {
    if (event.opens) {
      const position = line.insert(event.index)
      leftOf.set(event.index, neighbors(position, -1, event.index))
      rightOf.set(event.index, neighbors(position, 1, event.index))
    } else {
      for (const left of leftOf.get(event.index)) constrain(left, event.index)
      for (const right of rightOf.get(event.index)) constrain(event.index, right)
      line.remove(event.index)
    }
  }
  return constraints
}

/**
 * Moves each center as little as possible (least squares) so that every
 * constraint holds: the "satisfy" step of the variable placement with
 * separation constraints (VPSC) of the same paper. Windows are taken in
 * order; one that breaks a constraint with those on its left joins their
 * block, and a block sits at the average of where its windows want to be.
 *
 * @param {number[]} desired Center each window would like.
 * @param {{ left: number, right: number, gap: number }[]} constraints
 * @returns {number[]} Center of each window.
 */
function satisfyConstraints(desired, constraints) {
  const count = desired.length
  const incoming = Array.from({ length: count }, () => [])
  for (const constraint of constraints) incoming[constraint.right].push(constraint)
  const blockOf = new Array(count)
  const offset = new Float64Array(count)
  const blocks = []
  const position = index => blocks[blockOf[index]].position + offset[index]
  const order = desired.map((center, index) => index).sort((one, other) => desired[one] - desired[other] || one - other)
  for (const index of order) {
    let block = { members: [index], weight: 1, sum: desired[index], position: desired[index], incoming: incoming[index].slice() }
    blockOf[index] = blocks.length
    blocks.push(block)
    // Merges into the left while the most violated constraint into the block
    // is broken.
    for (;;) {
      let worst = null
      let worstViolation = 1e-9
      const current = blockOf[block.members[0]]
      block.incoming = block.incoming.filter(constraint => blockOf[constraint.left] !== current)
      for (const constraint of block.incoming) {
        const violation = position(constraint.left) + constraint.gap - position(constraint.right)
        if (violation > worstViolation) { worst = constraint; worstViolation = violation }
      }
      if (!worst) break
      const leftBlock = blocks[blockOf[worst.left]]
      // Offset the right block needs so the constraint holds exactly.
      const shift = offset[worst.left] + worst.gap - offset[worst.right]
      // The smaller block joins the larger, so each window moves O(log n) times.
      const [keep, join, joinShift] = leftBlock.members.length >= block.members.length
        ? [leftBlock, block, shift] : [block, leftBlock, -shift]
      const keepId = blockOf[keep.members[0]]
      for (const member of join.members) {
        offset[member] += joinShift
        blockOf[member] = keepId
        keep.members.push(member)
      }
      keep.sum += join.sum - joinShift * join.weight
      keep.weight += join.weight
      keep.position = keep.sum / keep.weight
      keep.incoming = keep.incoming.concat(join.incoming)
      block = keep
    }
  }
  return desired.map((center, index) => position(index))
}

/**
 * Groups of windows piled up on top of each other (see stackedReach), joined
 * with union-find over the close pairs, found with the windows ordered by
 * center.
 *
 * @returns {number[][]} Each group with more than one window.
 */
export function stackedGroups(boxes) {
  const parent = boxes.map((box, index) => index)
  const root = index => {
    while (parent[index] !== index) index = parent[index] = parent[parent[index]]
    return index
  }
  const centerX = index => boxes[index].x + boxes[index].width / 2
  const centerY = index => boxes[index].y + boxes[index].height / 2
  const widest = Math.max(...boxes.map(box => box.width))
  const order = boxes.map((box, index) => index).sort((one, other) => centerX(one) - centerX(other) || one - other)
  for (let leftRank = 0; leftRank < order.length; leftRank++) {
    const one = order[leftRank]
    for (let rightRank = leftRank + 1; rightRank < order.length; rightRank++) {
      const other = order[rightRank]
      const apartX = centerX(other) - centerX(one)
      // Ordered by center: past this, no window is close enough.
      if (apartX >= widest * stackedReach) break
      const width = Math.min(boxes[one].width, boxes[other].width)
      const height = Math.min(boxes[one].height, boxes[other].height)
      if (apartX < width * stackedReach && Math.abs(centerY(other) - centerY(one)) < height * stackedReach) {
        parent[root(one)] = root(other)
      }
    }
  }
  const groups = new Map()
  boxes.forEach((box, index) => {
    const key = root(index)
    if (!groups.has(key)) groups.set(key, [])
    groups.get(key).push(index)
  })
  return [...groups.values()].filter(group => group.length > 1)
}

/**
 * Lays each stack of windows out in a small grid around where the stack is,
 * like Exposé does with windows piled up: moving each one as little as
 * possible would only line them up in one long row. The grid has as many
 * columns as suit the shape of the free area.
 */
function unstack(boxes, padding, areaRatio) {
  for (const group of stackedGroups(boxes)) {
    const cellWidth = Math.max(...group.map(index => boxes[index].width)) + padding.horizontal
    const cellHeight = Math.max(...group.map(index => boxes[index].height)) + padding.vertical
    const columns = Math.min(group.length, Math.max(1, Math.round(Math.sqrt(group.length * areaRatio * cellHeight / cellWidth))))
    const rows = Math.ceil(group.length / columns)
    const centerX = group.reduce((sum, index) => sum + boxes[index].x + boxes[index].width / 2, 0) / group.length
    const centerY = group.reduce((sum, index) => sum + boxes[index].y + boxes[index].height / 2, 0) / group.length
    // Rows by height and each row by left/right, like the windows of the
    // stack on screen; ties keep the window order.
    const byCenterY = group.slice().sort((one, other) => (boxes[one].y + boxes[one].height / 2) - (boxes[other].y + boxes[other].height / 2) || one - other)
    const ordered = []
    for (let row = 0; row < rows; row++) {
      ordered.push(...byCenterY.slice(row * columns, (row + 1) * columns)
        .sort((one, other) => (boxes[one].x + boxes[one].width / 2) - (boxes[other].x + boxes[other].width / 2) || one - other))
    }
    ordered.forEach((index, position) => {
      const row = Math.floor(position / columns)
      // The last row, if shorter, is centered.
      const inRow = row === rows - 1 ? group.length - row * columns : columns
      const column = position - row * columns + (columns - inRow) / 2
      boxes[index].x = centerX + (column - (columns - 1) / 2) * cellWidth - boxes[index].width / 2
      boxes[index].y = centerY + (row - (rows - 1) / 2) * cellHeight - boxes[index].height / 2
    })
  }
}

/**
 * Spreads the windows from where they are on screen, like Exposé on a Mac,
 * moving each one as little as possible: first sideways, for the pairs that
 * need less movement that way (weighted by the shape of the free area, so a
 * wide area prefers to put windows side by side), and then up or down for the
 * rest. Every window keeps its left/right and above/below order with the
 * ones it is separated from.
 *
 * Sorting and the sweep take O(n log n); the line and the blocks are plain
 * arrays, which with the few windows of a desktop beat a balanced tree.
 *
 * @param {{ x: number, y: number, width: number, height: number }[]} boxes
 *   Real place of each window.
 * @param {{ horizontal: number, vertical: number }} padding Space between two
 *   windows, in real pixels (the title below each one is in vertical).
 * @param {number} areaRatio Width / height of the free area.
 * @returns {{ x: number, y: number, width: number, height: number }[]} New
 *   place of each window, same size, without overlaps.
 */
export function separateBoxes(boxes, padding, areaRatio) {
  const placed = boxes.map(box => ({ x: box.x, y: box.y, width: box.width, height: box.height }))
  unstack(placed, padding, areaRatio)
  const centerX = index => placed[index].x + placed[index].width / 2
  const centerY = index => placed[index].y + placed[index].height / 2
  const overlapX = (one, other) => (placed[one].width + placed[other].width) / 2 + padding.horizontal - Math.abs(centerX(one) - centerX(other))
  const overlapY = (one, other) => (placed[one].height + placed[other].height) / 2 + padding.vertical - Math.abs(centerY(one) - centerY(other))
  // Sideways when that moves less, measured against the shape of the area.
  const sideways = (one, other) => overlapX(one, other) <= overlapY(one, other) * areaRatio
  const horizontal = satisfyConstraints(placed.map((box, index) => centerX(index)), neighborConstraints(placed, "x", padding, sideways))
  horizontal.forEach((center, index) => { placed[index].x = center - placed[index].width / 2 })
  const vertical = satisfyConstraints(placed.map((box, index) => centerY(index)), neighborConstraints(placed, "y", padding, () => true))
  vertical.forEach((center, index) => { placed[index].y = center - placed[index].height / 2 })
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
export function exposeLayout(sizes, space) {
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
  const fitting = bounds => Math.min(space.maximumScale, space.width / bounds.width, (space.height - space.labelHeight) / bounds.height)
  // The scale decides the padding (in real pixels) and the padding the
  // spread. Each pass lowers the scale to the one that fits the last spread
  // (at least by scaleStep, so it always ends) and spreads again: the layout
  // is returned at a scale whose own spread fits, so the gap and the titles
  // keep their full size on screen.
  let scale = space.maximumScale
  let spread = spreadFor(scale)
  for (let pass = 0; pass < scalePassLimit; pass++) {
    const fit = fitting(boundsOf(spread))
    if (fit >= scale) break
    // An area too small for any scale still gets a (tiny) layout.
    if (scale <= minimumScale) break
    scale = Math.max(Math.min(fit, scale * (1 - scaleStep)), minimumScale)
    spread = spreadFor(scale)
  }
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
export function blendPlace(from, to, progress) {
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
export function slotPositions(windows, excluded) {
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
export function exitDirection(index, count) {
  if (count <= 1) return 0
  if (index === 0) return 1
  if (index === count - 1) return -1
  return 0
}
