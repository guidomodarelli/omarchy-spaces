import { test } from "node:test"
import assert from "node:assert/strict"
import { boxFor, edgeTarget, fromSides } from "../lib/snap-layouts.mjs"

const area = {
  x: 0, y: 26, width: 1920, height: 1054,
  outer: { left: 10, top: 10, right: 10, bottom: 10 },
  inner: { left: 5, top: 5, right: 5, bottom: 5 }, border: 2
}

test("superior central abre el selector y el centro de la pantalla conserva el movimiento libre", () => {
  for (const y of [0, 25, 30]) assert.deepEqual(edgeTarget(960, y, area), { picker: true })
  assert.equal(edgeTarget(960, 540, area), null)
  assert.equal(fromSides("full", "full"), null)
})

test("cuatro esquinas y cuatro lados previsualizan la misma zona que el teclado", () => {
  for (const [x, y, horizontal, vertical] of [
    [0, 0, "start", "start"], [1919, 0, "end", "start"],
    [8, 1079, "start", "end"], [1919, 1075, "end", "end"],
    [0, 520, "start", "full"], [1918, 520, "end", "full"],
    [430, 4, "full", "start"], [960, 1078, "full", "end"]
  ]) assert.deepEqual(edgeTarget(x, y, area), fromSides(horizontal, vertical))
  const first = edgeTarget(0, 0, area)
  assert.deepEqual(boxFor(area, first.layout.zones[first.index]), { x: 12, y: 38, width: 941, height: 508 })
})
