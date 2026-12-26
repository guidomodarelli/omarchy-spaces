import assert from "node:assert/strict"
import { test } from "node:test"
import { covered, dividersFor, hitBox, resizedPanes } from "../lib/snap-dividers.mjs"
import { divide, insetBox, maxZones, moveDivider, presets, zone, zoneBounds } from "../lib/snap-layouts.mjs"

const area = { x: 28, y: 38, width: 1601, height: 917,
  outer: { left: 11, right: 12, top: 5, bottom: 8 },
  inner: { left: 4, right: 6, top: 3, bottom: 2 }, border: 2 }

function groupFor(zones, indices = zones.map((tile, index) => index)) {
  return { area, panes: zones.map(tile => zoneBounds(area, tile)), members: indices.map(index => ({ index })) }
}

function checkCoverage(panes) {
  const total = panes.reduce((sum, pane) => sum + pane.width * pane.height, 0)
  assert.equal(total, area.width * area.height)
  for (const [index, pane] of panes.entries()) {
    assert.ok(pane.width > 0 && pane.height > 0 && pane.x >= area.x && pane.y >= area.y)
    assert.ok(pane.x + pane.width <= area.x + area.width && pane.y + pane.height <= area.y + area.height)
    for (const other of panes.slice(index + 1)) {
      assert.ok(pane.x + pane.width <= other.x || other.x + other.width <= pane.x
        || pane.y + pane.height <= other.y || other.y + other.height <= pane.y)
    }
  }
}

test("el tirador sigue al puntero píxel por píxel y conserva los márgenes asimétricos", () => {
  const group = groupFor(presets[0].zones)
  const [handle] = dividersFor(group)
  for (const delta of [0, 1, -1, 219, -157, 61]) {
    const panes = resizedPanes(group, handle, delta)
    assert.equal(panes[0].width, group.panes[0].width + delta)
    assert.equal(panes[1].width, group.panes[1].width - delta)
    const [left, right] = panes.map(pane => insetBox(area, pane))
    assert.equal(right.x - left.x - left.width, area.inner.left + area.inner.right + 2 * area.border)
    checkCoverage(panes)
  }
})

test("un diseño propio en T mueve las tres ventanas a lo ancho y solo dos a lo alto", () => {
  const zones = moveDivider(divide(divide([zone()], 0, "x"), 1, "y"), "x", 60, 86)
  const group = groupFor(zones)
  const handles = dividersFor(group)
  assert.equal(handles.length, 2)
  const panes = resizedPanes(group, handles.find(handle => handle.axis === "x"), -257)
  assert.deepEqual(panes.map((pane, index) => pane.width - group.panes[index].width), [-257, 257, 257])
  const adjusted = { ...group, panes }
  const split = resizedPanes(adjusted, dividersFor(adjusted).find(handle => handle.axis === "y"), 112)
  assert.equal(split[0], panes[0])
  assert.deepEqual(split.map((pane, index) => pane.height - panes[index].height), [0, 112, -112])
  assert.deepEqual(groupFor(zones), group)
  assert.equal(zones[0].width, 86)
  checkCoverage(split)
})

test("en cuadrantes, un borde que solo toca una esquina no arrastra la otra fila", () => {
  const zones = presets.find(layout => layout.id === "quarters").zones
  const group = groupFor(zones)
  const handles = dividersFor(group)
  assert.equal(handles.length, 4)
  const top = handles.find(handle => handle.axis === "x" && handle.start === area.y)
  const panes = resizedPanes(group, top, 68)
  assert.deepEqual(panes.slice(2), group.panes.slice(2))
  assert.equal(panes[1].x, group.panes[1].x + 68)
  assert.deepEqual(dividersFor(groupFor(zones, [0, 3])), [])
  assert.deepEqual(dividersFor(groupFor(zones, [0, 1])), [top])
})

test("los diseños hasta ocho ventanas conservan cobertura y límites tras arrastres sucesivos", () => {
  let seed = 20261221
  const random = limit => {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0
    return seed % limit
  }
  for (let attempt = 0; attempt < 80; attempt++) {
    let zones = [zone()]
    for (let i = 0; i < 45 && zones.length < maxZones; i++)
      zones = divide(zones, random(zones.length), random(7) < 4 ? "x" : "y", random(100) / 100)
    const group = groupFor(zones)
    for (let i = 0; i < 32; i++) {
      const handles = dividersFor(group)
      assert.ok(handles.length > 0)
      const handle = handles[random(handles.length)]
      group.panes = resizedPanes(group, handle, random(5000) - 2500)
      checkCoverage(group.panes)
    }
  }
})

test("un solapamiento parcial del área de clic oculta solo el tirador afectado", () => {
  const group = groupFor(presets.find(layout => layout.id === "quarters").zones)
  const boxes = dividersFor(group).map(hitBox)
  assert.equal(boxes.length, 4)
  for (const box of boxes) {
    const corner = { x: box.x - 9, y: box.y - 9, width: 10, height: 10 }
    assert.deepEqual(boxes.filter(candidate => covered(candidate, [corner])), [box])
    assert.equal(covered(box, [{ ...corner, x: box.x - 10 }]), false)
    assert.equal(covered(box, [{ ...corner, y: box.y + box.height }]), false)
    assert.equal(covered(box, [area]), true)
    assert.equal(covered(box, []), false)
  }
})

test("la zona de clic se centra en cada eje y no sobrepasa un tramo corto", () => {
  assert.deepEqual(hitBox({ axis: "x", boundary: 800, start: 26, end: 800 }),
    { x: 794, y: 355, width: 12, height: 116 })
  assert.deepEqual(hitBox({ axis: "y", boundary: 450, start: 100, end: 200 }),
    { x: 118, y: 444, width: 65, height: 12 })
})
