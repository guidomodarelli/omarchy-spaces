// Verifies which slot of the workspace-swipe.qml strip a repeated shortcut goes
// to while the strip is sliding (lib/strip.js).
// Run with: node --test tests/strip.test.mjs
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { test } from "node:test"
import vm from "node:vm"

const modulePath = new URL("../lib/strip.js", import.meta.url)

/**
 * Loads the module as QML does: `.pragma library` is a QML directive that
 * node's engine does not understand, so it is removed before evaluating it.
 */
function loadStrip() {
  const source = readFileSync(modulePath, "utf8").replace(/^\.pragma library\s*$/m, "")
  const context = vm.createContext({})
  vm.runInContext(source, context, { filename: modulePath.pathname })
  return context
}

const { extendTarget } = loadStrip()

/**
 * Builds a strip: currentId at slot 0 (the snapshot) and the other slots.
 * Returns what extendTarget needs plus the strip, so calls can be chained.
 */
function strip(currentId, desktops) {
  const places = new Map([[0, currentId], ...Object.entries(desktops).map(([position, id]) => [Number(position), id])])
  return {
    places,
    workspaceAt: position => places.get(position) ?? 0,
    positions: () => [...places.keys()],
  }
}

/** Applies a new destination to the strip as the QML's extend() does. */
function extend(state, targetIndex, committedId, destinationId) {
  const target = extendTarget(state.workspaceAt, state.positions(), targetIndex, committedId, destinationId)
  if (target.place) state.places.set(target.index, destinationId)
  return target
}

test("going from 2 to 1, the 3 goes to the right of the 2 instead of being discarded", () => {
  // Super + 1 from 2: the snapshot of 2 at 0 and the 1 to the left.
  const state = strip(2, { [-1]: 1 })
  const target = extend(state, -1, 1, 3)
  assert.deepEqual({ ...target }, { index: 1, place: true })
  assert.equal(state.workspaceAt(1), 3)
  assert.equal(state.workspaceAt(-1), 1, "The 1 must stay where it was")
})

test("quickly alternating 1 and 2 and then going to 3 ends on 3", () => {
  const state = strip(2, { [-1]: 1 })
  let index = -1
  let committed = 1
  for (const destination of [2, 1, 2, 1, 3]) {
    index = extend(state, index, committed, destination).index
    committed = destination
  }
  assert.equal(state.workspaceAt(index), 3)
  assert.deepEqual([-1, 0, 1].map(state.workspaceAt), [1, 2, 3], "The desktops must end up in order")
})

test("going back to a desktop already in the strip does not duplicate it", () => {
  // Super + 2 from 1, then 3 and back to 1 (the snapshot).
  const state = strip(1, { 1: 2, 2: 3 })
  const target = extend(state, 2, 3, 1)
  assert.deepEqual({ ...target }, { index: 0, place: false })
  assert.equal(state.workspaceAt(1), 2, "The 2 must not be overwritten by the 1")
})

test("a destination next to the current one goes in the neighboring slot", () => {
  const state = strip(1, { 1: 2 })
  assert.deepEqual({ ...extend(state, 1, 2, 3) }, { index: 2, place: true })
})

test("a destination with no slot in order goes past the snapshot and never on top of it", () => {
  // From 3 to 1 and then the 2, which would go between the 1 and the snapshot of 3.
  const state = strip(3, { [-1]: 1 })
  const target = extend(state, -1, 1, 2)
  assert.notEqual(target.index, 0)
  assert.equal(state.workspaceAt(target.index), 2)
  assert.equal(state.workspaceAt(0), 3, "The snapshot is not changed")
})

test("a desktop beyond the destination is replaced by the destination", () => {
  // From 1 to 5 (slot 1) and then to 7 (slot 2), and back to 6.
  const state = strip(1, { 1: 5, 2: 7 })
  const target = extend(state, 2, 7, 6)
  // The 5 is not between 7 and 6: its slot, the neighbor of 7, becomes 6's.
  assert.deepEqual({ ...target }, { index: 1, place: true })
  assert.equal(state.workspaceAt(1), 6)
})
