import { test } from "node:test"
import assert from "node:assert/strict"
import { boxFor, divide, edgeTarget, fromSides, maxSavedLayouts, maxZones, minSpan,
  moveDivider, presets, readLayouts, units, validZones, zone, zoneBounds } from "../lib/snap-layouts.mjs"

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

test("todos los diseños predefinidos se pueden guardar sin solapamientos", () => {
  for (const layout of presets) assert.ok(validZones(layout.zones), layout.id)
})

test("el fondo de las sugerencias no invade los paneles ni la ventana vecina con bordes asimétricos", () => {
  const monitor = { ...area, x: 35, width: 1691, height: 925, outer: { left: 24, right: 9, top: 7, bottom: 20 } }
  const zones = moveDivider(presets.find(layout => layout.id === "main").zones, "x", 60, 86)
  const [left, upper, lower] = zones.map(tile => zoneBounds(monitor, tile))
  assert.equal(left.x, monitor.x)
  assert.equal(left.y, monitor.y)
  assert.equal(left.x + left.width, upper.x)
  assert.equal(upper.x + upper.width, monitor.x + monitor.width)
  assert.equal(upper.y + upper.height, lower.y)
  assert.equal(lower.y + lower.height, monitor.y + monitor.height)
  assert.equal(lower.x, upper.x)
  const occupied = boxFor(monitor, zones[0])
  assert.equal(occupied.x + occupied.width + monitor.inner.right + monitor.border, upper.x)
})

test("se puede dividir una zona, ajustar las proporciones y reutilizarlas en otra pantalla", () => {
  const halves = divide([zone()], 0, "x")
  const original = divide(halves, 1, "y")
  const wide = moveDivider(original, "x", 60, 86)
  const custom = moveDivider(wide, "y", 60, 45)
  assert.deepEqual(custom, [zone(0, 0, 86), zone(86, 0, 34, 45), zone(86, 45, 34, 75)])
  assert.equal(original[0].width, 60)
  assert.equal(halves.length, 2)
  const document = { version: 1, layouts: [{ name: "Edición", zones: custom }] }
  const restored = readLayouts(JSON.parse(JSON.stringify(document)))
  assert.deepEqual(restored, document.layouts)
  const second = { ...area, width: 2561 }
  const left = boxFor(second, restored[0].zones[0])
  const right = boxFor(second, restored[0].zones[1])
  assert.equal(right.x - left.x - left.width, 2 * (area.inner.left + area.border))
  assert.equal(right.x + right.width, second.width - area.outer.right - area.border)
})

test("los límites del editor impiden áreas vacías o imposibles de seleccionar", () => {
  const initial = presets[0].zones
  for (const to of [-300, 0, 130, 999]) {
    const zones = moveDivider(initial, "x", 60, to)
    assert.equal(Math.min(...zones.map(tile => tile.width)), minSpan)
    assert.ok(validZones(zones))
  }
  assert.equal(moveDivider(initial, "y", units, 20), initial)
  const quarters = presets.find(layout => layout.id === "quarters").zones
  let zones = quarters
  for (let index = 3; index >= 0; index--) zones = divide(zones, index, "x")
  assert.equal(zones.length, maxZones)
  assert.equal(divide(zones, 0, "y"), zones)
  assert.equal(divide(zones, 0, "x"), zones)
  assert.ok(validZones(zones))
})

test("un archivo con versión desconocida, zonas inválidas o nombres repetidos queda sin sobrescribir", () => {
  const layout = { name: "Trabajo", zones: presets[0].zones }
  assert.deepEqual(readLayouts({ version: 1, layouts: [] }), [])
  for (const invalid of [null, {}, { version: 2, layouts: [layout] },
    { version: 1, layouts: [layout, layout] }, { version: 1, layouts: [{ ...layout, name: " " }] },
    { version: 1, layouts: Array.from({ length: maxSavedLayouts + 1 }, (_, index) => ({ ...layout, name: String(index) })) }])
    assert.equal(readLayouts(invalid), null)
  for (const zones of [[zone()], [zone(0, 0, 61), zone(60, 0, 60)], [zone(0, 0, 59), zone(60, 0, 60)],
    [zone(0, 0, 60), zone(70, 0, 60)], [zone(0.1, 0, 60), zone(60, 0, 60)]])
    assert.equal(readLayouts({ version: 1, layouts: [{ name: "Edición", zones }] }), null)
})
