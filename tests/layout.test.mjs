// Verifies the place of each window in the window picker grid (lib/layout.mjs).
// Run with: node --test tests/layout.test.mjs
import assert from "node:assert/strict"
import { test } from "node:test"
import * as layout from "../lib/layout.mjs"

const space = { width: 1792, height: 700, gap: 24, labelHeight: 30, maximumScale: 0.8 }

/** True if two places overlap, counting the title below each one. */
function overlap(first, second) {
  return first.x < second.x + second.width && second.x < first.x + first.width
    && first.y < second.y + second.height + space.labelHeight && second.y < first.y + first.height + space.labelHeight
}

test("every window shares one scale, so a large window stays larger than a small one", () => {
  const sizes = [{ width: 1600, height: 1000 }, { width: 800, height: 500 }, { width: 400, height: 900 }]
  const places = layout.exposeLayout(sizes, space)
  assert.equal(places.length, 3)
  const scales = places.map((place, index) => place.width / sizes[index].width)
  for (const [index, place] of places.entries()) {
    assert.ok(Math.abs(place.height / sizes[index].height - scales[0]) < 1e-9, "Width and height keep the window's proportions")
    assert.ok(Math.abs(scales[index] - scales[0]) < 1e-9, "All windows use the same scale")
  }
  assert.ok(places[0].width > places[1].width, "The large window must stay larger than the small one")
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

test("windows keep their arrangement on screen instead of lining up in one row", () => {
  // A desktop like the one reported: two on the left, one above the other, a
  // tall one on the right and a floating one over the middle.
  const topLeft = { x: 12, y: 68, width: 941, height: 478 }
  const bottomLeft = { x: 12, y: 590, width: 941, height: 478 }
  const right = { x: 967, y: 68, width: 941, height: 1000 }
  const middle = { x: 446, y: 209, width: 1100, height: 734 }
  const [topLeftPlace, bottomLeftPlace, rightPlace, middlePlace] = layout.exposeLayout([topLeft, bottomLeft, right, middle], space)
  assertFitsWithoutOverlap([topLeftPlace, bottomLeftPlace, rightPlace, middlePlace])
  assert.ok(bottomLeftPlace.y >= topLeftPlace.y + topLeftPlace.height, "The bottom left window stays below the top left one")
  assert.ok(rightPlace.x >= topLeftPlace.x + topLeftPlace.width && rightPlace.x >= bottomLeftPlace.x + bottomLeftPlace.width, "The right window stays right of both left ones")
  assert.ok(middlePlace.x >= topLeftPlace.x + topLeftPlace.width && middlePlace.x + middlePlace.width <= rightPlace.x, "The middle window stays between the left and right ones")
  // The floating window is centered on screen, so it stays in the middle of
  // the group instead of going to the top or the bottom.
  const groupTop = Math.min(topLeftPlace.y, rightPlace.y, middlePlace.y)
  const groupBottom = Math.max(bottomLeftPlace.y + bottomLeftPlace.height, rightPlace.y + rightPlace.height, middlePlace.y + middlePlace.height)
  const groupMiddle = (groupTop + groupBottom) / 2
  const middleCenter = middlePlace.y + middlePlace.height / 2
  assert.ok(Math.abs(middleCenter - groupMiddle) < (groupBottom - groupTop) * 0.1, "The middle window stays vertically centered")
  assert.ok(Math.abs(middlePlace.x + middlePlace.width / 2 - space.width / 2) < space.width * 0.05, "The middle window stays horizontally centered")
})

test("windows that do not overlap keep their place, only shrunk", () => {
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


test("any set of windows fits without overlapping, and those not piled up keep who is left of whom", () => {
  let seed = 11
  const random = () => (seed = (seed * 1103515245 + 12345) % 2147483648) / 2147483648
  for (let round = 0; round < 200; round++) {
    const count = 1 + Math.floor(random() * 20)
    const sizes = Array.from({ length: count }, () => {
      const width = 200 + random() * 1700
      const height = 150 + random() * 900
      return { x: random() * (1920 - width), y: random() * (1080 - height), width, height }
    })
    const places = layout.exposeLayout(sizes, space)
    assertFitsWithoutOverlap(places)
    // Piled up windows are laid out in a grid of their own.
    const piled = new Set(layout.stackedGroups(sizes).flat())
    for (let first = 0; first < count; first++) {
      for (let second = 0; second < count; second++) {
        // Apart on screen sideways (with room for the gap), they keep their order.
        if (!piled.has(first) && !piled.has(second) && sizes[first].x + sizes[first].width + 30 <= sizes[second].x) {
          assert.ok(places[first].x < places[second].x, `Window ${first} must stay left of ${second} (round ${round})`)
        }
      }
    }
  }
})

test("a cascade of piled up windows spreads in a grid instead of one long row", () => {
  // Floating windows opened one over the other, 36 px apart, three at each step.
  const cascade = Array.from({ length: 12 }, (_, index) => ({ x: 410 + (index % 4) * 36, y: 173 + (index % 4) * 36, width: 1100, height: 734 }))
  const places = layout.exposeLayout(cascade, space)
  assertFitsWithoutOverlap(places)
  const rows = new Set(places.map(place => Math.round(place.y)))
  assert.ok(rows.size >= 2 && rows.size <= 4, `Twelve piled up windows go in a few rows (got ${rows.size})`)
  const smallest = Math.min(...places.map(place => place.width))
  assert.ok(smallest > 200, `Each one stays readable (narrowest ${Math.round(smallest)} px)`)
})

test("in a small area the gap and the titles keep their size even if the scale takes several passes", () => {
  // Reported by the review: the scale settles slowly here, and shrinking it
  // without spreading again let a title cover the window below.
  const small = { width: 628, height: 207, gap: 24, labelHeight: 30, maximumScale: 0.8 }
  const sizes = [[54, 514, 198, 388], [815, 606, 307, 299], [352, 449, 828, 444], [497, 261, 410, 128]]
    .map(([x, y, width, height]) => ({ x, y, width, height }))
  const places = layout.exposeLayout(sizes, small)
  for (let first = 0; first < places.length; first++) {
    for (let second = first + 1; second < places.length; second++) {
      const one = places[first]
      const other = places[second]
      // Apart sideways by the gap, or apart vertically by the title and the gap.
      const sideways = one.x + one.width + small.gap <= other.x + 1 || other.x + other.width + small.gap <= one.x + 1
      const stacked = one.y + one.height + small.labelHeight + small.gap <= other.y + 1 || other.y + other.height + small.labelHeight + small.gap <= one.y + 1
      assert.ok(sideways || stacked, `Windows ${first} and ${second} must keep the gap and the title between them`)
    }
  }
})
