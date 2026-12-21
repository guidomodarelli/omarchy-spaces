import assert from "node:assert/strict"
import { test } from "node:test"
import { adoptedGroup, adoptTolerance, restoredPanes } from "../lib/snap-adjust.mjs"
import { dividersFor, resizedPanes } from "../lib/snap-dividers.mjs"
import { insetBox, presets, validZones, zone, zoneBounds } from "../lib/snap-layouts.mjs"

const area = { x: 28, y: 38, width: 1601, height: 917,
  outer: { left: 11, right: 12, top: 5, bottom: 8 },
  inner: { left: 4, right: 6, top: 3, bottom: 2 }, border: 2 }
const preset = id => presets.find(layout => layout.id === id)
const half = 60

function groupFor(layout, indices) {
  return { layout, area, workspaceId: 1, screen: "DP-1", panes: layout.zones.map(tile => zoneBounds(area, tile)),
    members: indices.map(index => ({ address: "a" + index, index, stable: "1" + index })) }
}

// El marco que dibuja Hyprland al soltar el borde, corrido unos píxeles.
function frameFor(tile, offset = 0) {
  const box = insetBox(area, zoneBounds(area, tile))
  return { x: box.x + offset, y: box.y - offset, width: box.width - offset, height: box.height + offset }
}

function checkCoverage(panes) {
  assert.equal(panes.reduce((sum, pane) => sum + pane.width * pane.height, 0), area.width * area.height)
}

test("estirar un cuadrante sobre el cuadrante libre conserva el grupo con una mitad", () => {
  const group = groupFor(preset("quarters"), [0, 1, 2])
  const adopted = adoptedGroup(group, "a1", frameFor(zone(half, 0, half, 2 * half), adoptTolerance - 5))
  assert.ok(adopted)
  assert.deepEqual(adopted.layout.zones, [zone(0, 0, half, half), zone(half, 0, half, 2 * half), zone(0, half, half, half)])
  assert.equal(adopted.layout.id, "adjusted")
  assert.deepEqual(adopted.members.map(member => [member.address, member.index]), [["a0", 0], ["a1", 1], ["a2", 2]])
  assert.deepEqual(adopted.panes[1], zoneBounds(area, zone(half, 0, half, 2 * half)))
  checkCoverage(adopted.panes)
})

test("el diseño adoptado toma el nombre de un diseño conocido si tiene su misma forma", () => {
  const adopted = adoptedGroup(groupFor(preset("quarters"), [0, 1]), "a0", frameFor(zone(0, 0, half, 2 * half)))
  assert.equal(adopted.layout.id, "main")
  assert.equal(adopted.members.find(member => member.address === "a0").index, 0)
  assert.ok(validZones(adopted.layout.zones))
})

test("encoger una mitad deja libre el resto de su zona", () => {
  const adopted = adoptedGroup(groupFor(preset("halves"), [0, 1]), "a0", frameFor(zone(0, 0, half, half)))
  assert.deepEqual(adopted.layout.zones, [zone(0, 0, half, half), zone(half, 0, half), zone(0, half, half, half)])
  assert.deepEqual(adopted.members.map(member => member.index), [0, 1])
  checkCoverage(adopted.panes)
})

test("mover una ventana al cuadrante libre intercambia su zona con el hueco", () => {
  const adopted = adoptedGroup(groupFor(preset("quarters"), [0, 1, 2]), "a2", frameFor(zone(half, half, half, half)))
  assert.ok(adopted)
  assert.deepEqual(adopted.panes[adopted.members[2].index], zoneBounds(area, zone(half, half, half, half)))
  checkCoverage(adopted.panes)
})

test("un ajuste que tapa otra ventana, deja una zona partida o no llega a un borde disuelve el grupo", () => {
  const quarters = groupFor(preset("quarters"), [0, 1, 2])
  assert.equal(adoptedGroup(quarters, "a0", frameFor(zone(0, 0, half, 2 * half))), null)
  assert.equal(adoptedGroup(groupFor(preset("columns"), [0, 2]), "a0", frameFor(zone(0, 0, 80, half))), null)
  const box = frameFor(zone(half, 0, half, 2 * half))
  assert.equal(adoptedGroup(quarters, "a1", Object.assign({}, box, { height: box.height - 200 })), null)
  assert.equal(adoptedGroup(quarters, "a1", frameFor(zone(half, 0, half, 2 * half), adoptTolerance + 1)), null)
  assert.equal(adoptedGroup(quarters, "ausente", box), null)
})

test("un retoque que deja la ventana en su misma zona la saca del grupo", () => {
  assert.equal(adoptedGroup(groupFor(preset("halves"), [0, 1]), "a1", frameFor(zone(half, 0, half), 7)), null)
})

test("el ajuste respeta los bordes movidos con el separador", () => {
  const group = groupFor(preset("halves"), [0, 1])
  const [divider] = dividersFor(group)
  const dragged = Object.assign({}, group, { panes: resizedPanes(group, divider, 180) })
  const shrunk = { x: dragged.panes[0].x, y: dragged.panes[0].y, width: dragged.panes[0].width, height: 400 }
  const box = insetBox(area, Object.assign({}, shrunk, { height: zoneBounds(area, zone(0, 0, half, half)).height }))
  const adopted = adoptedGroup(dragged, "a0", box)
  assert.equal(adopted.panes[0].width, dragged.panes[0].width)
  assert.deepEqual(adopted.layout.zones[0], zone(0, 0, half, half))
  checkCoverage(adopted.panes)
})

test("el doble clic devuelve el separador a la proporción del diseño", () => {
  for (const id of ["halves", "wide", "quarters"]) {
    const group = groupFor(preset(id), preset(id).zones.map((tile, index) => index))
    for (const divider of dividersFor(group)) {
      const moved = Object.assign({}, group, { panes: resizedPanes(group, divider, -137) })
      const [current] = dividersFor(moved).filter(candidate => candidate.axis === divider.axis
        && candidate.indices.includes(divider.indices[0]))
      assert.deepEqual(restoredPanes(moved, current), group.panes)
    }
  }
})

test("el doble clic sobre un separador ya ubicado no cambia nada", () => {
  const group = groupFor(preset("wide"), [0, 1])
  const [divider] = dividersFor(group)
  assert.equal(restoredPanes(group, divider), group.panes)
})

test("dos separadores independientes alineados a mano siguen admitiendo ajustes", () => {
  const layout = { name: "Escalonado", zones: [zone(0, 0, half, half), zone(half, 0, half, half),
    zone(0, half, 40, half), zone(40, half, 80, half)] }
  const group = groupFor(layout, [0, 1, 2, 3])
  const bottom = dividersFor(group).find(divider => divider.axis === "x" && divider.indices.includes(2))
  const aligned = Object.assign({}, group, { panes: resizedPanes(group, bottom, group.panes[0].width - group.panes[2].width) })
  assert.equal(aligned.panes[2].x + aligned.panes[2].width, aligned.panes[0].x + aligned.panes[0].width)
  const shrunk = Object.assign({}, aligned.panes[0], { height: zoneBounds(area, zone(0, 0, half, 40)).height })
  const adopted = adoptedGroup(aligned, "a0", insetBox(area, shrunk))
  assert.ok(adopted)
  assert.ok(validZones(adopted.layout.zones))
  assert.deepEqual(adopted.layout.zones[0], zone(0, 0, half, 40))
  checkCoverage(adopted.panes)
})
