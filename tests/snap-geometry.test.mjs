import assert from "node:assert/strict"
import { spawnSync } from "node:child_process"
import { test } from "node:test"
import { boxFor, divide, fromSides, insetBox, readLayouts, zone, zoneBounds } from "../lib/snap-layouts.mjs"
import { dividersFor, resizedPanes } from "../lib/snap-dividers.mjs"

// Contrato compartido con geometry.tiled_box. El monitor de Lua es global,
// la vista de QML local. El protocolo compara x, y, ancho y alto globales.
test("la previsualización coincide píxel a píxel con Lua en las ocho posiciones", () => {
  const seed = 20261221
  let state = seed
  const random = limit => {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0
    return state % limit
  }
  const input = []
  const previews = []
  // Construir las mismas zonas con las acciones del editor y volver a
  // leerlas como si se hubiera reiniciado el shell.
  const halves = divide([zone()], 0, "x")
  const layouts = [
    { name: "halves", zones: halves },
    { name: "rows", zones: divide([zone()], 0, "y") },
    { name: "quarters", zones: divide(divide(halves, 1, "y"), 0, "y") }
  ]
  const saved = readLayouts(JSON.parse(JSON.stringify({ version: 1, layouts })))
  const separator = "\x1f"
  for (let i = 0; i < 200; i++) {
    const monitor = { x: random(6000) - 3000, y: random(1000) - 500,
      width: 1600 + random(2577), height: 900 + random(1600), scale: [1, 1.25, 1.5, 2][i % 4], transform: i % 8 }
    const margins = () => ({ left: random(26), top: random(40), right: random(26), bottom: random(30) })
    const reserved = margins()
    const rotated = monitor.transform % 2 === 1
    const width = Math.floor((rotated ? monitor.height : monitor.width) / monitor.scale)
    const height = Math.floor((rotated ? monitor.width : monitor.height) / monitor.scale)
    const area = { x: reserved.left, y: reserved.top, width: width - reserved.left - reserved.right,
      height: height - reserved.top - reserved.bottom, outer: margins(), inner: margins(), border: i % 21 }
    for (const horizontal of ["start", "end", "full"]) {
      for (const vertical of ["start", "end", "full"]) {
        const choice = fromSides(horizontal, vertical)
        if (!choice) continue
        const box = boxFor(area, choice.layout.zones[choice.index])
        const design = saved.find(layout => layout.name === choice.layout.id)
        const index = design.name === "quarters" ? [0, 2, 1, 3][choice.index] : choice.index
        assert.deepEqual(boxFor(area, design.zones[index]), box)
        // Volver al punto de partida con el tirador de un grupo debe
        // reproducir la caja de Lua, incluso con escalas y márgenes impares.
        const group = { area, panes: design.zones.map(tile => zoneBounds(area, tile)),
          members: design.zones.map((tile, index) => ({ index })) }
        for (const divider of dividersFor(group).filter(handle => handle.indices.includes(index))) {
          const moved = { ...group, panes: resizedPanes(group, divider, 7) }
          const next = dividersFor(moved).find(handle => handle.id === divider.id)
          const returned = resizedPanes(moved, next, -7)
          assert.deepEqual(insetBox(area, returned[index]), box)
        }
        previews.push([box.x + monitor.x, box.y + monitor.y, box.width, box.height, "."].join(separator))
        input.push([...Object.values(monitor), ...Object.values(reserved), ...Object.values(area.outer),
          ...Object.values(area.inner), area.border, horizontal, vertical, "."].join(separator))
      }
    }
  }
  const result = spawnSync(process.env.SPACES_LUA || "lua", ["tests/snap-geometry-driver.lua"], {
    input: input.join("\n") + "\n"
  })
  assert.equal(result.status, 0, result.stderr?.toString() || result.error?.message)
  assert.equal(result.stderr.length, 0)
  const actual = result.stdout.toString().trimEnd().split("\n")
  assert.equal(actual.length, previews.length)
  for (let i = 0; i < previews.length; i++)
    assert.equal(actual[i], previews[i], "Semilla " + seed + ", caso " + input[i])
  assert.ok(result.stdout.equals(Buffer.from(previews.join("\n") + "\n")))
})

test("al salir del maximizado las mitades recuperan el borde y los márgenes bajo la barra", () => {
  const area = { x: 0, y: 26, width: 1920, height: 1054,
    outer: { left: 10, top: 10, right: 10, bottom: 10 },
    inner: { left: 5, top: 5, right: 5, bottom: 5 }, border: 2 }
  const rows = ["start", "end"].map(side => [0, 0, 1920, 1080, 1, 0, 0, 26, 0, 0,
    ...Object.values(area.outer), ...Object.values(area.inner), area.border, side, "full", "."].join("\x1f"))
  const result = spawnSync(process.env.SPACES_LUA || "lua", ["tests/snap-geometry-driver.lua"], {
    input: rows.join("\n") + "\n"
  })
  assert.equal(result.status, 0, result.stderr?.toString())
  const boxes = divide([zone()], 0, "x").map(tile => boxFor(area, tile))
  assert.deepEqual(boxes, [{ x: 12, y: 38, width: 941, height: 1030 }, { x: 967, y: 38, width: 941, height: 1030 }])
  assert.equal(result.stdout.toString(), boxes.map(box => [box.x, box.y, box.width, box.height, "."].join("\x1f") + "\n").join(""))
})
