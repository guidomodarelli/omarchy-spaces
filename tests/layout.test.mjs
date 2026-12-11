// Verifies the slot of each card in the window picker grid (lib/layout.js).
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
const space = { availableWidth: 1792, availableHeight: 700, gap: 24, labelHeight: 30, maximumCardWidth: 640, screenWidth: 1920, screenHeight: 1080 }
const area = { panelWidth: 1920, top: 300, availableHeight: 700, gap: 24, labelHeight: 30 }

function slots(count) {
  const size = layout.gridSize(count, space)
  return Array.from({ length: count }, (_, position) => layout.cardSlot(position, count, size, area))
}

test("picks the columns that make the cards largest, without exceeding the maximum", () => {
  assert.equal(layout.gridSize(1, space).columns, 1)
  assert.equal(layout.gridSize(1, space).width, 640)
  const four = layout.gridSize(4, space)
  assert.equal(four.columns, 2)
  assert.ok(Math.abs(four.height - four.width * 1080 / 1920) < 1e-9, "The card keeps the monitor aspect ratio")
})

test("with the same possible size, windows go side by side", () => {
  // With two windows, one or two columns reach the 640 maximum: two wins.
  const two = layout.gridSize(2, space)
  assert.equal(two.columns, 2)
  assert.equal(two.width, 640)
  const placed = slots(2)
  assert.equal(placed[0].y, placed[1].y, "Both in the same row")
})

test("an incomplete row stays centered, as on a Mac", () => {
  const three = slots(3)
  const size = layout.gridSize(3, space)
  if (size.columns === 2) {
    const center = three[2].x + three[2].width / 2
    assert.ok(Math.abs(center - 960) <= 1, "The lone card of the last row goes in the center: " + center)
  }
  const one = slots(1)[0]
  assert.ok(Math.abs(one.x + one.width / 2 - 960) <= 1, "A single card goes in the center")
})

test("cards do not overlap and the block fits in the free height", () => {
  for (const count of [2, 3, 5, 7]) {
    const placed = slots(count)
    for (let first = 0; first < placed.length; first++) {
      for (let second = first + 1; second < placed.length; second++) {
        const a = placed[first]
        const b = placed[second]
        const apart = a.x + a.width <= b.x || b.x + b.width <= a.x || a.y + a.height <= b.y || b.y + b.height <= a.y
        assert.ok(apart, `With ${count} cards, card ${first} and card ${second} overlap`)
      }
    }
    const bottom = Math.max(...placed.map(slot => slot.y + slot.height))
    assert.ok(bottom <= area.top + area.availableHeight + 1, `With ${count} cards the block exceeds the free height`)
  }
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
