// Verifies the place of each window in the window picker grid (lib/layout.js).
// Run with: node --test tests/layout.test.mjs
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { test } from "node:test"
import vm from "node:vm"

const modulePath = new URL("../lib/layout.js", import.meta.url)

/** Loads the module as QML does: `.pragma library` is a QML directive that node does not understand. */
function loadLayout() {
  const source = readFileSync(modulePath, "utf8").replace(/^\.pragma library\s*$/m, "")
  const context = vm.createContext({})
  vm.runInContext(source, context, { filename: modulePath.pathname })
  return context
}

const layout = loadLayout()
const space = { width: 1792, height: 700, gap: 24, labelHeight: 30, maximumScale: 0.8 }

/** True if two places overlap, counting the title below each one. */
function overlap(first, second) {
  return first.x < second.x + second.width && second.x < first.x + first.width
    && first.y < second.y + second.height + space.labelHeight && second.y < first.y + first.height + space.labelHeight
}

test("each window fills its cell keeping its proportions", () => {
  const sizes = [{ width: 1600, height: 1000 }, { width: 800, height: 500 }, { width: 400, height: 900 }]
  const places = layout.exposeLayout(sizes, space)
  assert.equal(places.length, 3)
  for (const [index, place] of places.entries()) {
    assert.ok(Math.abs(place.width / place.height - sizes[index].width / sizes[index].height) < 1e-9, "Width and height keep the window's proportions")
  }
  assert.ok(Math.abs(places[0].width - places[1].width) < 1e-9, "Two windows of the same shape get the same size, whatever their real one")
})

test("a single window is shrunk to the maximum scale and centered", () => {
  const [place] = layout.exposeLayout([{ width: 1000, height: 500 }], space)
  assert.equal(place.width, 800)
  assert.equal(place.height, 400)
  assert.equal(place.x, Math.round((space.width - 800) / 2))
  assert.equal(place.y, Math.round((space.height - 400 - space.labelHeight) / 2))
})

/** Checks that every place fits in the free area and none overlaps another. */
function assertFitsWithoutOverlap(places) {
  for (const place of places) {
    assert.ok(place.x >= 0 && place.x + place.width <= space.width + 1, "Each window must fit in the width")
    assert.ok(place.y >= 0 && place.y + place.height + space.labelHeight <= space.height + 1, "Each window and its title must fit in the height")
  }
  for (let first = 0; first < places.length; first++) {
    for (let second = first + 1; second < places.length; second++) {
      assert.ok(!overlap(places[first], places[second]), `Windows ${first} and ${second} must not overlap`)
    }
  }
}

test("many stacked windows fit in the free area without overlapping, in several rows", () => {
  const sizes = Array.from({ length: 7 }, (_, index) => ({ x: index * 40, y: index * 30, width: 900 + index * 60, height: 700 - index * 40 }))
  const places = layout.exposeLayout(sizes, space)
  assertFitsWithoutOverlap(places)
  assert.ok(new Set(places.map(place => place.y)).size > 1, "Seven large windows must use more than one row")
})

test("the grid follows where the windows are on screen: upper ones first, left to right", () => {
  // A desktop like the one reported: two on the left, one above the other, a
  // tall one on the right and a floating one over the middle.
  const topLeft = { x: 12, y: 68, width: 941, height: 478 }
  const bottomLeft = { x: 12, y: 590, width: 941, height: 478 }
  const right = { x: 967, y: 68, width: 941, height: 1000 }
  const middle = { x: 446, y: 209, width: 1100, height: 734 }
  const [topLeftPlace, bottomLeftPlace, rightPlace, middlePlace] = layout.exposeLayout([topLeft, bottomLeft, right, middle], space)
  assertFitsWithoutOverlap([topLeftPlace, bottomLeftPlace, rightPlace, middlePlace])
  assert.ok(topLeftPlace.x < rightPlace.x, "The top left window stays left of the right one")
  assert.ok(bottomLeftPlace.y >= topLeftPlace.y + topLeftPlace.height, "The bottom left window stays below the top left one")
})

test("twelve tiled windows fill a grid instead of a diagonal", () => {
  // Hyprland's dwindle spiral: each window takes half of what is left.
  const dwindle = []
  let free = { x: 10, y: 10, width: 1900, height: 1060 }
  for (let index = 0; index < 12; index++) {
    if (index === 11) { dwindle.push(free); break }
    const vertical = index % 2 === 0
    const first = vertical ? { ...free, width: free.width / 2 - 5 } : { ...free, height: free.height / 2 - 5 }
    free = vertical ? { ...free, x: free.x + free.width / 2 + 5, width: free.width / 2 - 5 } : { ...free, y: free.y + free.height / 2 + 5, height: free.height / 2 - 5 }
    dwindle.push(first)
  }
  const places = layout.exposeLayout(dwindle, space)
  assertFitsWithoutOverlap(places)
  const rows = new Map()
  for (const place of places) rows.set(Math.round(place.y + place.height), (rows.get(Math.round(place.y + place.height)) ?? 0) + 1)
  assert.ok(rows.size >= 2 && rows.size <= 4, "Twelve windows go in a few rows")
  assert.ok(Math.max(...rows.values()) >= 4, "Each row holds several windows side by side")
  const smallest = Math.min(...places.map(place => place.width * place.height))
  assert.ok(smallest > 150 * 80, "Even the smallest window of the spiral stays readable")
})

test("side by side windows stay side by side", () => {
  const left = { x: 0, y: 0, width: 960, height: 1080 }
  const right = { x: 960, y: 0, width: 960, height: 1080 }
  const [leftPlace, rightPlace] = layout.exposeLayout([left, right], space)
  assert.ok(Math.abs(leftPlace.y - rightPlace.y) <= 1, "Side by side windows stay at the same height")
  assert.ok(rightPlace.x > leftPlace.x + leftPlace.width, "The right one stays right, with a gap")
})

test("a window opened centered over another goes beside it in a wide area", () => {
  const browser = { x: 0, y: 56, width: 1920, height: 1024 }
  const terminal = { x: 192, y: 161, width: 1536, height: 813 }
  const places = layout.exposeLayout([browser, terminal], space)
  assertFitsWithoutOverlap(places)
  assert.ok(places[0].x + places[0].width <= places[1].x, "The earlier window goes left and the later one right")
})

test("windows at the same place do not stay stacked", () => {
  const places = layout.exposeLayout(Array.from({ length: 3 }, () => ({ x: 0, y: 0, width: 1920, height: 1080 })), space)
  assertFitsWithoutOverlap(places)
})

test("no windows or windows with no size do not break the layout", () => {
  assert.deepEqual([...layout.exposeLayout([], space)], [])
  const [place] = layout.exposeLayout([{ width: 0, height: undefined }], space)
  assert.ok(place.width > 0 && place.height > 0)
})

test("those that are outside take no slot and the others shift", () => {
  const windows = ["a", "b", "c", "d"]
  assert.deepEqual([...layout.slotPositions(windows, [])], [0, 1, 2, 3])
  assert.deepEqual([...layout.slotPositions(windows, ["a"])], [-1, 0, 1, 2], "Without the first")
  assert.deepEqual([...layout.slotPositions(windows, ["c"])], [0, 1, -1, 2], "Without one in the middle")
  assert.deepEqual([...layout.slotPositions(windows, ["d"])], [0, 1, 2, -1], "Without the last")
  assert.deepEqual([...layout.slotPositions(windows, ["b", "d"])], [0, -1, 1, -1], "Without two")
})

test("the card that leaves fades toward where the gap closes", () => {
  assert.equal(layout.exitDirection(0, 3), 1, "The first, toward the right")
  assert.equal(layout.exitDirection(2, 3), -1, "The last, toward the left")
  assert.equal(layout.exitDirection(1, 3), 0, "One in the middle, inward")
  assert.equal(layout.exitDirection(0, 1), 0, "The only one, inward")
})

test("while the bar grows each window moves in a straight line between both layouts", () => {
  const from = { x: 100, y: 200, width: 400, height: 300 }
  const to = { x: 140, y: 260, width: 320, height: 240 }
  assert.deepEqual({ ...layout.blendPlace(from, to, 0) }, from)
  assert.deepEqual({ ...layout.blendPlace(from, to, 1) }, to)
  assert.deepEqual({ ...layout.blendPlace(from, to, 0.5) }, { x: 120, y: 230, width: 360, height: 270 })
  assert.deepEqual({ ...layout.blendPlace(from, to, 2) }, to, "Out of range it is clamped")
})
